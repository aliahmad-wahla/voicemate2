import 'dart:convert';

import 'package:http/http.dart' as http;

import 'app_state.dart';

/// Federated client (FR-07, FR-09). Only model weights, an example COUNT and
/// aggregate accuracy/loss numbers leave the device. No audio, text or corrections.
class FederatedClient {
  static Map<String, String> get _headers =>
      {'X-API-Key': app.apiKey, 'Content-Type': 'application/json'};

  static Uri _u(String path, [Map<String, String>? q]) {
    final base = Uri.parse(app.serverUrl);
    return base.replace(path: '${base.path}$path'.replaceAll('//', '/'), queryParameters: q);
  }

  /// One federated round for this client. Returns a human readable summary.
  static Future<String> syncRound() async {
    try {
      // 1. Download the current global model (FR-09).
      final g = await http
          .get(_u('/api/model', {'client_id': app.clientId}), headers: _headers)
          .timeout(const Duration(seconds: 20));
      if (g.statusCode == 401) throw 'Server rejected the API key.';
      if (g.statusCode != 200) throw 'Server error ${g.statusCode}.';
      final gj = jsonDecode(g.body) as Map<String, dynamic>;
      if (gj['weights'] != null) {
        await app.applyGlobalWeights(gj['weights'] as List<dynamic>, gj['round'] as int);
      }

      // 2. Local training on data kept on this device (FR-07).
      final user = await app.userExamples();
      final data = [...app.model.seed, ...user];
      final (lossB, accB) = app.model.evaluate(data);
      app.model.train(data, epochs: 5, lr: 0.3);
      final (lossA, accA) = app.model.evaluate(data);

      // 3. Upload only the model update.
      final r = await http
          .post(_u('/api/update'),
              headers: _headers,
              body: jsonEncode({
                'client_id': app.clientId,
                'num_examples': data.length,
                'weights': app.model.weights,
                'metrics': {
                  'acc_before': accB,
                  'acc_after': accA,
                  'loss_before': lossB,
                  'loss_after': lossA,
                },
              }))
          .timeout(const Duration(seconds: 30));
      if (r.statusCode != 200) throw 'Upload failed (${r.statusCode}): ${r.body}';
      final rj = jsonDecode(r.body) as Map<String, dynamic>;
      await app.persistModel();

      // 4. If the server aggregated (FedAvg), fetch the new global model right away.
      var msg = 'Trained on ${data.length} local examples '
          '(accuracy ${(accB * 100).toStringAsFixed(1)}% → ${(accA * 100).toStringAsFixed(1)}%). '
          'Update sent.';
      if (rj['aggregated'] == true) {
        final g2 = await http
            .get(_u('/api/model', {'client_id': app.clientId}), headers: _headers)
            .timeout(const Duration(seconds: 20));
        final j2 = jsonDecode(g2.body) as Map<String, dynamic>;
        if (j2['weights'] != null) {
          await app.applyGlobalWeights(j2['weights'] as List<dynamic>, j2['round'] as int);
          await app.personalize(epochs: 3); // keep this user's corrections on top of the global model
          msg += ' Global model round ${j2['round']} received.';
        }
      } else {
        msg += ' Waiting for other clients (${rj['pending']}/${rj['min_clients']}).';
      }
      app.setSync(msg);
      return msg;
    } catch (e) {
      final msg = 'Sync failed: $e';
      app.setSync(msg);
      return msg;
    }
  }

  /// FR-10: training monitor data from the server.
  static Future<Map<String, dynamic>?> fetchStatus() async {
    try {
      final r = await http.get(_u('/api/status')).timeout(const Duration(seconds: 10));
      if (r.statusCode != 200) return null;
      return jsonDecode(r.body) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }
}
