"""End-to-end check of the federated protocol with 3 simulated phones (no real data leaves a 'device')."""
import json, os, sys, threading, time, urllib.request
os.environ.setdefault("STATE_FILE", "/tmp/vm_state_test.json")
os.environ["MIN_CLIENTS"] = "3"
if os.path.exists(os.environ["STATE_FILE"]): os.remove(os.environ["STATE_FILE"])
import app as srv
from voicemate_model import *

t = threading.Thread(target=lambda: srv.app.run(port=8099), daemon=True); t.start(); time.sleep(1)
B = "http://127.0.0.1:8099"; H = {"X-API-Key": srv.API_KEY, "Content-Type": "application/json"}
def call(path, body=None):
    r = urllib.request.Request(B + path, data=json.dumps(body).encode() if body else None, headers=H)
    return json.load(urllib.request.urlopen(r))

intents, seed = load_seed()
users = {  # each user's private corrections (personal phrasing)
    "u1": [("ring fatima", 1), ("ring sara", 1), ("ring omar", 1), ("ring the boss", 1)],
    "u2": [("ping ali hello", 2), ("ping mom i am late", 2), ("ping dad ok", 2)],
    "u3": [("launch the facebook thing", 0), ("fire up youtube", 0), ("fire up maps", 0)],
}
for rnd in range(3):
    for cid, extra in users.items():
        g = call(f"/api/model?client_id={cid}")
        m = IntentModel(len(intents))
        if g["weights"]: m.w = list(g["weights"])
        else: m.train(seed, epochs=30)
        data = seed + extra * 3
        lb, ab = m.evaluate(data)
        m.train(data, epochs=5, lr=0.3)
        la, aa = m.evaluate(data)
        res = call("/api/update", {"client_id": cid, "num_examples": len(data), "weights": m.w,
              "metrics": {"acc_before": ab, "acc_after": aa, "loss_before": lb, "loss_after": la}})
    print("round", res["round"], "aggregated", res["aggregated"])
st = call("/api/status")
for h in st["history"]: print(h)
g = call("/api/model")
m = IntentModel(len(intents)); m.w = g["weights"]
for q in ["ring fatima", "ping bilal hello", "fire up gmail", "call ali", "what time is it"]:
    p = m.probs(featurize(q)); print(q, "->", intents[max(range(6), key=lambda c: p[c])])
assert st["round"] == 3
bad = urllib.request.Request(B + "/api/update", data=b"{}", headers={"Content-Type": "application/json"})
try: urllib.request.urlopen(bad); print("FAIL: unauthenticated accepted")
except urllib.error.HTTPError as e: print("unauth rejected:", e.code)
