import 'package:flutter/material.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../actions.dart';
import '../app_state.dart';
import '../intent_model.dart';

const _icons = <String, IconData>{
  'open_app': Icons.apps,
  'call_contact': Icons.call,
  'send_sms': Icons.sms,
  'web_search': Icons.search,
  'tell_time': Icons.access_time,
  'show_history': Icons.history,
};

class AssistantScreen extends StatefulWidget {
  const AssistantScreen({super.key});

  @override
  State<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends State<AssistantScreen> {
  final SpeechToText _speech = SpeechToText();
  final TextEditingController _input = TextEditingController();
  bool _speechReady = false;
  bool _listening = false;
  String _transcript = '';
  String? _status;

  // pending prediction awaiting the user's confirmation (Algorithm 4.1, steps f-h)
  String? _cmd;
  Prediction? _pred;
  ActionResult? _result;

  @override
  void dispose() {
    _speech.stop();
    _input.dispose();
    super.dispose();
  }

  Future<void> _toggleListen() async {
    if (_listening) {
      await _speech.stop();
      setState(() => _listening = false);
      return;
    }
    if (!_speechReady) {
      _speechReady = await _speech.initialize(
        onStatus: (s) {
          if ((s == 'done' || s == 'notListening') && mounted) setState(() => _listening = false);
        },
        onError: (e) {
          if (mounted) {
            setState(() {
              _listening = false;
              _status = 'Speech error: ${e.errorMsg}';
            });
          }
        },
      );
      if (!_speechReady) {
        setState(() => _status = 'Speech recognition unavailable. Check the microphone permission, or type your command.');
        return;
      }
    }
    setState(() {
      _listening = true;
      _transcript = '';
      _status = 'Listening…';
      _pred = null;
      _result = null;
    });
    await _speech.listen(
      onResult: (r) {
        if (!mounted) return;
        setState(() => _transcript = r.recognizedWords);
        if (r.finalResult && r.recognizedWords.trim().isNotEmpty) {
          setState(() => _listening = false);
          _handleCommand(r.recognizedWords);
        }
      },
      listenFor: const Duration(seconds: 20),
      pauseFor: const Duration(seconds: 3),
    );
  }

  void _handleCommand(String text) {
    final t = text.trim();
    if (t.isEmpty) return;
    final p = app.predict(t);
    setState(() {
      _cmd = t;
      _pred = p;
      _result = null;
      _status = null;
    });
  }

  Future<void> _confirm() async {
    final cmd = _cmd!, pred = _pred!;
    final res = await executeIntent(pred.intent, cmd);
    await app.record(cmd, pred.intent, pred.intent, false);
    if (!mounted) return;
    setState(() {
      _result = res;
      _pred = null;
    });
  }

  Future<void> _wrong() async {
    final cmd = _cmd!, pred = _pred!;
    final chosen = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Padding(
            padding: EdgeInsets.all(8),
            child: Text('What did you want to do?', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
          ),
          for (final i in app.model.intents)
            ListTile(
              leading: Icon(_icons[i]),
              title: Text(intentLabels[i] ?? i),
              enabled: i != pred.intent,
              onTap: () => Navigator.pop(context, i),
            ),
        ]),
      ),
    );
    if (chosen == null) return;
    await app.record(cmd, pred.intent, chosen, true);
    final res = await executeIntent(chosen, cmd);
    if (!mounted) return;
    setState(() {
      _result = ActionResult(res.ok, 'Saved your correction on this device. ${res.message}');
      _pred = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const SizedBox(height: 8),
        Center(
          child: GestureDetector(
            onTap: _toggleListen,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              width: _listening ? 132 : 116,
              height: _listening ? 132 : 116,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _listening ? cs.error : cs.primary,
                boxShadow: [BoxShadow(color: cs.primary.withAlpha(90), blurRadius: _listening ? 28 : 12, spreadRadius: _listening ? 6 : 0)],
              ),
              child: Icon(_listening ? Icons.stop : Icons.mic, color: Colors.white, size: 54),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Center(child: Text(_listening ? 'Listening… tap to stop' : 'Tap the mic and speak', style: Theme.of(context).textTheme.titleMedium)),
        if (_status != null) Padding(padding: const EdgeInsets.only(top: 6), child: Center(child: Text(_status!, textAlign: TextAlign.center, style: TextStyle(color: cs.error)))),
        if (_transcript.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Center(child: Text('“$_transcript”', textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge)),
          ),
        const SizedBox(height: 18),
        TextField(
          controller: _input,
          textInputAction: TextInputAction.send,
          decoration: InputDecoration(
            hintText: 'Or type a command, e.g. "call ali"',
            border: const OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(28))),
            suffixIcon: IconButton(
              icon: const Icon(Icons.send),
              onPressed: () {
                final t = _input.text;
                _input.clear();
                setState(() => _transcript = t);
                _handleCommand(t);
              },
            ),
          ),
          onSubmitted: (t) {
            _input.clear();
            setState(() => _transcript = t);
            _handleCommand(t);
          },
        ),
        const SizedBox(height: 18),
        if (_pred != null) _predictionCard(context),
        if (_result != null)
          Card(
            color: _result!.ok ? cs.primaryContainer : cs.errorContainer,
            child: ListTile(
              leading: Icon(_result!.ok ? Icons.check_circle : Icons.error_outline),
              title: Text(_result!.message),
            ),
          ),
        if (_pred == null && _result == null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Try: "open whatsapp", "call ali", "text mom I am late", "search for weather", "what time is it", "show history".\n\n'
              'Your voice stays on this device. If I guess wrong, correct me and I will learn.',
              textAlign: TextAlign.center,
              style: TextStyle(color: cs.outline),
            ),
          ),
      ],
    );
  }

  Widget _predictionCard(BuildContext context) {
    final p = _pred!;
    return Card(
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(_icons[p.intent], size: 30),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(intentLabels[p.intent] ?? p.intent, style: Theme.of(context).textTheme.titleMedium),
                Text(p.fromMemory ? 'From your earlier correction' : 'Confidence ${(p.confidence * 100).toStringAsFixed(0)}%'),
              ]),
            ),
          ]),
          const SizedBox(height: 6),
          Text('Command: "$_cmd"'),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: FilledButton.icon(onPressed: _confirm, icon: const Icon(Icons.check), label: const Text('Yes, run it'))),
            const SizedBox(width: 10),
            Expanded(child: OutlinedButton.icon(onPressed: _wrong, icon: const Icon(Icons.close), label: const Text('No, fix it'))),
          ]),
        ]),
      ),
    );
  }
}
