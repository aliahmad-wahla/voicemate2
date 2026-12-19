"""VoiceMate federated server: FedAvg aggregation + monitoring dashboard (FR-08, FR-09, FR-10).

Run:  pip install -r requirements.txt && python app.py
Env:  VOICEMATE_API_KEY (default 'voicemate-demo-key'), MIN_CLIENTS (default 2), PORT (default 8080)
Clients only ever send model weights + counts/metrics. No audio, text or corrections are accepted.
"""
import hmac
import json
import os
import threading
import time

from flask import Flask, jsonify, request, Response

API_KEY = os.environ.get("VOICEMATE_API_KEY", "voicemate-demo-key")
MIN_CLIENTS = int(os.environ.get("MIN_CLIENTS", "2"))
STATE_FILE = os.environ.get("STATE_FILE", os.path.join(os.path.dirname(__file__), "state.json"))

with open(os.path.join(os.path.dirname(__file__), "seed_intents.json")) as f:
    INTENTS = json.load(f)["intents"]
DIM = 1024
NUM_PARAMS = len(INTENTS) * DIM + len(INTENTS)

app = Flask(__name__)
lock = threading.Lock()

state = {
    "round": 0,                # number of completed rounds
    "global_weights": None,    # flat list or None until first aggregation
    "pending": {},             # client_id -> {num_examples, weights, metrics}
    "known_clients": {},       # client_id -> last_seen
    "history": [],             # per-round monitoring records
}


def save_state():
    with open(STATE_FILE, "w") as f:
        json.dump(state, f)


if os.path.exists(STATE_FILE):
    try:
        with open(STATE_FILE) as f:
            state.update(json.load(f))
    except Exception:
        pass


def authorized():
    key = request.headers.get("X-API-Key", "")
    return hmac.compare_digest(key.encode(), API_KEY.encode())


def fedavg():
    """FedAvg (McMahan et al.): w = sum_k (n_k / n) * w_k. Caller holds the lock."""
    updates = list(state["pending"].items())
    total = sum(u["num_examples"] for _, u in updates)
    agg = [0.0] * NUM_PARAMS
    for _, u in updates:
        share = u["num_examples"] / total
        w = u["weights"]
        for i in range(NUM_PARAMS):
            agg[i] += share * w[i]

    def wavg(key):
        vals = [(u["num_examples"], u["metrics"].get(key)) for _, u in updates
                if u["metrics"].get(key) is not None]
        n = sum(a for a, _ in vals)
        return round(sum(a * b for a, b in vals) / n, 4) if n else None

    state["round"] += 1
    state["global_weights"] = agg
    state["history"].append({
        "round": state["round"],
        "time": time.strftime("%Y-%m-%d %H:%M:%S"),
        "clients": len(updates),
        "client_ids": [c[:8] for c, _ in updates],
        "total_examples": total,
        "acc_before": wavg("acc_before"),
        "acc_after": wavg("acc_after"),
        "loss_before": wavg("loss_before"),
        "loss_after": wavg("loss_after"),
    })
    state["pending"] = {}
    save_state()


@app.get("/api/model")
def get_model():
    if not authorized():
        return jsonify(error="unauthorized"), 401
    cid = request.args.get("client_id")
    with lock:
        if cid:
            state["known_clients"][cid] = time.time()
        return jsonify(round=state["round"], intents=INTENTS, dim=DIM,
                       weights=state["global_weights"])


@app.post("/api/update")
def post_update():
    if not authorized():
        return jsonify(error="unauthorized"), 401
    body = request.get_json(silent=True) or {}
    cid = str(body.get("client_id", ""))[:64]
    weights = body.get("weights")
    n = body.get("num_examples")
    if (not cid or not isinstance(weights, list) or len(weights) != NUM_PARAMS
            or not isinstance(n, int) or n <= 0):
        return jsonify(error="bad update"), 400
    if any((not isinstance(x, (int, float))) or x != x or abs(x) > 1e4 for x in weights):
        return jsonify(error="bad weights"), 400
    metrics = body.get("metrics") or {}
    metrics = {k: float(v) for k, v in metrics.items()
               if k in ("acc_before", "acc_after", "loss_before", "loss_after")
               and isinstance(v, (int, float))}
    with lock:
        state["known_clients"][cid] = time.time()
        state["pending"][cid] = {"num_examples": n, "weights": weights, "metrics": metrics}
        aggregated = False
        if len(state["pending"]) >= MIN_CLIENTS:
            fedavg()
            aggregated = True
        else:
            save_state()
        return jsonify(ok=True, aggregated=aggregated, round=state["round"],
                       pending=len(state["pending"]), min_clients=MIN_CLIENTS)


@app.post("/api/aggregate")
def force_aggregate():
    if not authorized():
        return jsonify(error="unauthorized"), 401
    with lock:
        if not state["pending"]:
            return jsonify(error="no pending updates"), 400
        fedavg()
        return jsonify(ok=True, round=state["round"])


@app.get("/api/status")
def status():
    # Read-only monitoring data (no weights). Open so the dashboard / app can show it.
    with lock:
        now = time.time()
        return jsonify(
            round=state["round"], min_clients=MIN_CLIENTS,
            pending=len(state["pending"]),
            registered_clients=len(state["known_clients"]),
            active_clients_5min=sum(1 for t in state["known_clients"].values() if now - t < 300),
            has_global_model=state["global_weights"] is not None,
            history=state["history"][-50:],
        )


DASH = """<!doctype html><meta charset=utf-8><meta name=viewport content="width=device-width,initial-scale=1">
<title>VoiceMate Federated Server</title>
<style>body{font-family:system-ui,sans-serif;margin:24px;max-width:900px;background:#f6f7fb;color:#1b1b1f}
.cards{display:flex;gap:12px;flex-wrap:wrap}.c{background:#fff;border-radius:12px;padding:14px 18px;min-width:150px;box-shadow:0 1px 3px #0002}
.c b{font-size:28px;display:block}table{border-collapse:collapse;width:100%;background:#fff;margin-top:18px;border-radius:12px;overflow:hidden}
td,th{padding:8px 10px;border-bottom:1px solid #eee;text-align:left;font-size:14px}th{background:#eef}
button{padding:8px 14px;border:0;border-radius:8px;background:#4f46e5;color:#fff;cursor:pointer}input{padding:7px}</style>
<h2>VoiceMate &ndash; Federated Training Monitor</h2>
<div class=cards id=cards></div>
<p><input id=key placeholder="API key" type=password> <button onclick=agg()>Aggregate pending now</button> <span id=msg></span></p>
<table><thead><tr><th>Round<th>Time<th>Clients<th>Examples<th>Acc before<th>Acc after<th>Loss before<th>Loss after</tr></thead><tbody id=rows></tbody></table>
<script>
const f=v=>v==null?'-':v;
async function load(){const s=await (await fetch('/api/status')).json();
cards.innerHTML=[['Completed rounds',s.round],['Pending updates',s.pending+' / '+s.min_clients],['Registered clients',s.registered_clients],['Active (5 min)',s.active_clients_5min]].map(x=>`<div class=c>${x[0]}<b>${x[1]}</b></div>`).join('');
rows.innerHTML=s.history.slice().reverse().map(h=>`<tr><td>${h.round}<td>${h.time}<td>${h.clients}<td>${h.total_examples}<td>${f(h.acc_before)}<td>${f(h.acc_after)}<td>${f(h.loss_before)}<td>${f(h.loss_after)}</tr>`).join('')}
async function agg(){const r=await fetch('/api/aggregate',{method:'POST',headers:{'X-API-Key':key.value}});msg.textContent=r.ok?'Aggregated.':'Failed: '+(await r.text());load()}
load();setInterval(load,4000)
</script>"""


@app.get("/")
def dashboard():
    return Response(DASH, mimetype="text/html")


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=int(os.environ.get("PORT", "8080")))
