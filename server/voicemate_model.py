"""Reference implementation of the VoiceMate intent model (mirror of app/lib/intent_model.dart).

Features: hashed unigrams + bigrams (FNV-1a, 1024 buckets), L2 normalised.
Classifier: multinomial logistic regression (softmax) trained with per-sample SGD.
Weights layout (flat, shared by app and server): W[K][D] row-major, followed by b[K].
"""
import json
import math
import os
import re

DIM = 1024
SEED_PATH = os.path.join(os.path.dirname(__file__), "seed_intents.json")


def fnv1a(s: str) -> int:
    h = 0x811C9DC5
    for byte in s.encode("utf-8"):
        h ^= byte
        h = (h * 16777619) & 0xFFFFFFFF
    return h


def tokenize(text: str):
    return re.sub(r"[^a-z0-9\s]", " ", text.lower()).split()


def featurize(text: str):
    toks = tokenize(text)
    grams = list(toks) + [f"{toks[i]}_{toks[i+1]}" for i in range(len(toks) - 1)]
    feats = {}
    for g in grams:
        i = fnv1a(g) % DIM
        feats[i] = feats.get(i, 0.0) + 1.0
    norm = math.sqrt(sum(v * v for v in feats.values()))
    if norm > 0:
        feats = {i: v / norm for i, v in feats.items()}
    return feats


def load_seed():
    with open(SEED_PATH) as f:
        d = json.load(f)
    data = []
    for k, intent in enumerate(d["intents"]):
        for t in d["examples"][intent]:
            data.append((t, k))
    return d["intents"], data


class IntentModel:
    def __init__(self, k):
        self.k = k
        self.w = [0.0] * (k * DIM + k)

    def probs(self, feats):
        z = []
        for c in range(self.k):
            s = self.w[self.k * DIM + c]
            base = c * DIM
            for i, v in feats.items():
                s += self.w[base + i] * v
            z.append(s)
        m = max(z)
        e = [math.exp(x - m) for x in z]
        t = sum(e)
        return [x / t for x in e]

    def train(self, data, epochs=8, lr=0.8):
        # deterministic order (no RNG) so every client starts identically
        for _ in range(epochs):
            for text, y in data:
                f = featurize(text)
                p = self.probs(f)
                for c in range(self.k):
                    g = p[c] - (1.0 if c == y else 0.0)
                    base = c * DIM
                    for i, v in f.items():
                        self.w[base + i] -= lr * g * v
                    self.w[self.k * DIM + c] -= lr * g

    def evaluate(self, data):
        if not data:
            return 0.0, 0.0
        loss, ok = 0.0, 0
        for text, y in data:
            p = self.probs(featurize(text))
            loss += -math.log(max(p[y], 1e-12))
            ok += 1 if max(range(self.k), key=lambda c: p[c]) == y else 0
        return loss / len(data), ok / len(data)
