import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'intent_model.dart';
import 'storage.dart';

const intentLabels = <String, String>{
  'open_app': 'Open an app',
  'call_contact': 'Call a contact / number',
  'send_sms': 'Send a text message',
  'web_search': 'Search the web',
  'tell_time': 'Tell the time / date',
  'show_history': 'Show command history',
};

/// Central app controller: model, storage, personalization, settings.
class AppController extends ChangeNotifier {
  final Storage storage = Storage();
  late IntentModel model;
  final Map<String, String> memory = {}; // normalized command -> corrected intent
  final ValueNotifier<int> tab = ValueNotifier(0);

  bool ready = false;
  String serverUrl = 'http://10.0.2.2:8080';
  String apiKey = 'voicemate-demo-key';
  String clientId = '';
  int globalRound = 0;
  String lastSyncMessage = 'Not synced yet';

  Future<void> init() async {
    await storage.init();
    model = await IntentModel.loadSeed();

    final saved = await storage.getKv('model');
    var loaded = false;
    if (saved != null) {
      try {
        loaded = model.setWeights(jsonDecode(saved) as List<dynamic>);
      } catch (_) {}
    }
    if (!loaded) {
      model.trainSeed();
      await _saveModel();
    }

    serverUrl = await storage.getKv('server_url') ?? serverUrl;
    apiKey = await storage.getKv('api_key') ?? apiKey;
    globalRound = int.tryParse(await storage.getKv('global_round') ?? '') ?? 0;
    var id = await storage.getKv('client_id');
    if (id == null) {
      final r = Random.secure();
      id = List.generate(16, (_) => r.nextInt(16).toRadixString(16)).join();
      await storage.setKv('client_id', id);
    }
    clientId = id;

    await _rebuildMemory();
    ready = true;
    notifyListeners();
  }

  Future<void> _saveModel() => storage.setKv('model', jsonEncode(model.weights));

  Future<void> _rebuildMemory() async {
    memory.clear();
    final cmds = await storage.commands(); // newest first
    for (final c in cmds.reversed) {
      if (c.corrected) memory[normalizeText(c.text)] = c.finalIntent;
    }
  }

  Future<void> saveSettings(String url, String key) async {
    serverUrl = url.trim().replaceAll(RegExp(r'/+$'), '');
    apiKey = key.trim();
    await storage.setKv('server_url', serverUrl);
    await storage.setKv('api_key', apiKey);
    notifyListeners();
  }

  /// FR-02 + FR-06: prediction that takes stored corrections into account.
  Prediction predict(String text) {
    final remembered = memory[normalizeText(text)];
    if (remembered != null) return Prediction(remembered, 1.0, fromMemory: true);
    return model.predict(text);
  }

  /// FR-04/05/06: store the command (and correction) locally, then personalize.
  Future<void> record(String text, String predicted, String finalIntent, bool corrected) async {
    await storage.addCommand(text, predicted, finalIntent, corrected);
    if (corrected) {
      memory[normalizeText(text)] = finalIntent;
      await personalize(epochs: 4);
    }
    notifyListeners();
  }

  /// Local training data = built-in seed phrases + this user's own commands.
  /// Corrections are repeated 3x so they carry more weight than confirmations.
  Future<List<Example>> userExamples() async {
    final out = <Example>[];
    for (final c in await storage.commands()) {
      final idx = model.intents.indexOf(c.finalIntent);
      if (idx < 0) continue;
      for (var i = 0; i < (c.corrected ? 3 : 1); i++) {
        out.add(Example(c.text, idx));
      }
    }
    return out;
  }

  Future<void> personalize({int epochs = 5}) async {
    final user = await userExamples();
    if (user.isEmpty) return;
    model.train([...model.seed, ...user], epochs: epochs, lr: 0.3);
    await _saveModel();
  }

  Future<int> correctionCount() async =>
      (await storage.commands()).where((c) => c.corrected).length;

  Future<void> applyGlobalWeights(List<dynamic> weights, int round) async {
    if (model.setWeights(weights)) {
      globalRound = round;
      await storage.setKv('global_round', '$round');
      await _saveModel();
      notifyListeners();
    }
  }

  Future<void> persistModel() => _saveModel();

  void setSync(String msg) {
    lastSyncMessage = msg;
    notifyListeners();
  }

  void changed() => notifyListeners();
}

final app = AppController();
