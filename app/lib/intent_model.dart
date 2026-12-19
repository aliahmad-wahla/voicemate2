import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;

/// On-device intent model (FR-02, FR-06, FR-07).
/// Hashed uni/bi-gram features + multinomial logistic regression trained by SGD.
/// Weight layout is identical to the federated server: W[K][D] row-major then b[K].
/// (The report names TensorFlow Lite; trainable weights are needed for on-device
/// federated training, so the same model family is implemented natively in Dart.)
const int kDim = 1024;

class Prediction {
  final String intent;
  final double confidence;
  final bool fromMemory; // true if an earlier user correction decided it
  const Prediction(this.intent, this.confidence, {this.fromMemory = false});
}

class Example {
  final String text;
  final int label;
  const Example(this.text, this.label);
}

int _fnv1a(String s) {
  int h = 0x811C9DC5;
  for (final b in utf8.encode(s)) {
    h ^= b;
    h = (h * 16777619) & 0xFFFFFFFF;
  }
  return h;
}

String normalizeText(String t) =>
    t.toLowerCase().replaceAll(RegExp(r'[^a-z0-9\s]'), ' ').trim().replaceAll(RegExp(r'\s+'), ' ');

Map<int, double> featurize(String text) {
  final toks = normalizeText(text).split(' ').where((e) => e.isNotEmpty).toList();
  final grams = <String>[...toks];
  for (var i = 0; i < toks.length - 1; i++) {
    grams.add('${toks[i]}_${toks[i + 1]}');
  }
  final f = <int, double>{};
  for (final g in grams) {
    final i = _fnv1a(g) % kDim;
    f[i] = (f[i] ?? 0) + 1.0;
  }
  var n = 0.0;
  for (final v in f.values) {
    n += v * v;
  }
  n = sqrt(n);
  if (n > 0) {
    f.updateAll((k, v) => v / n);
  }
  return f;
}

class IntentModel {
  final List<String> intents;
  late Float64List w; // K*D + K

  List<Example> seed = [];

  IntentModel(this.intents) {
    w = Float64List(intents.length * kDim + intents.length);
  }

  int get k => intents.length;
  int get numParams => k * kDim + k;

  static Future<IntentModel> loadSeed() async {
    final raw = jsonDecode(await rootBundle.loadString('assets/seed_intents.json'));
    final intents = List<String>.from(raw['intents']);
    final m = IntentModel(intents);
    final ex = raw['examples'] as Map<String, dynamic>;
    for (var c = 0; c < intents.length; c++) {
      for (final t in List<String>.from(ex[intents[c]])) {
        m.seed.add(Example(t, c));
      }
    }
    return m;
  }

  List<double> _probs(Map<int, double> f) {
    final z = List<double>.filled(k, 0);
    for (var c = 0; c < k; c++) {
      var s = w[k * kDim + c];
      final base = c * kDim;
      f.forEach((i, v) => s += w[base + i] * v);
      z[c] = s;
    }
    final m = z.reduce(max);
    var t = 0.0;
    for (var c = 0; c < k; c++) {
      z[c] = exp(z[c] - m);
      t += z[c];
    }
    for (var c = 0; c < k; c++) {
      z[c] /= t;
    }
    return z;
  }

  Prediction predict(String text) {
    final p = _probs(featurize(text));
    var best = 0;
    for (var c = 1; c < k; c++) {
      if (p[c] > p[best]) best = c;
    }
    return Prediction(intents[best], p[best]);
  }

  /// Deterministic SGD (no RNG) so every fresh install starts from identical weights.
  void train(List<Example> data, {int epochs = 5, double lr = 0.3}) {
    for (var e = 0; e < epochs; e++) {
      for (final ex in data) {
        final f = featurize(ex.text);
        final p = _probs(f);
        for (var c = 0; c < k; c++) {
          final g = p[c] - (c == ex.label ? 1.0 : 0.0);
          final base = c * kDim;
          f.forEach((i, v) => w[base + i] -= lr * g * v);
          w[k * kDim + c] -= lr * g;
        }
      }
    }
  }

  void trainSeed() {
    w = Float64List(numParams);
    train(seed, epochs: 30, lr: 0.8);
  }

  /// Returns (loss, accuracy).
  (double, double) evaluate(List<Example> data) {
    if (data.isEmpty) return (0.0, 0.0);
    var loss = 0.0;
    var ok = 0;
    for (final ex in data) {
      final p = _probs(featurize(ex.text));
      loss += -log(max(p[ex.label], 1e-12));
      var best = 0;
      for (var c = 1; c < k; c++) {
        if (p[c] > p[best]) best = c;
      }
      if (best == ex.label) ok++;
    }
    return (loss / data.length, ok / data.length);
  }

  List<double> get weights => w.toList();

  bool setWeights(List<dynamic> incoming) {
    if (incoming.length != numParams) return false;
    w = Float64List.fromList(incoming.map((e) => (e as num).toDouble()).toList());
    return true;
  }
}
