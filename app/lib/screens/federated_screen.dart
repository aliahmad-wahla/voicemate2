import 'package:flutter/material.dart';

import '../app_state.dart';
import '../federated.dart';

class FederatedScreen extends StatefulWidget {
  const FederatedScreen({super.key});

  @override
  State<FederatedScreen> createState() => _FederatedScreenState();
}

class _FederatedScreenState extends State<FederatedScreen> {
  late final TextEditingController _url = TextEditingController(text: app.serverUrl);
  late final TextEditingController _key = TextEditingController(text: app.apiKey);
  bool _busy = false;
  Map<String, dynamic>? _status;
  String? _statusErr;
  int _localExamples = 0;
  int _corrections = 0;
  double _localAcc = 0;

  @override
  void initState() {
    super.initState();
    _refreshLocal();
  }

  Future<void> _refreshLocal() async {
    final user = await app.userExamples();
    final (_, acc) = app.model.evaluate([...app.model.seed, ...user]);
    final corr = await app.correctionCount();
    if (!mounted) return;
    setState(() {
      _localExamples = user.length;
      _corrections = corr;
      _localAcc = acc;
    });
  }

  Future<void> _sync() async {
    await app.saveSettings(_url.text, _key.text);
    setState(() => _busy = true);
    final msg = await FederatedClient.syncRound();
    await _refreshLocal();
    await _loadStatus();
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _loadStatus() async {
    await app.saveSettings(_url.text, _key.text);
    final s = await FederatedClient.fetchStatus();
    if (!mounted) return;
    setState(() {
      _status = s;
      _statusErr = s == null ? 'Could not reach the server at ${app.serverUrl}' : null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final hist = (_status?['history'] as List<dynamic>?) ?? [];
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('On this device', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 6),
                Text('Your commands & corrections: $_localExamples examples ($_corrections corrections)\n'
                    'Local accuracy: ${(_localAcc * 100).toStringAsFixed(1)}%\n'
                    'Global model round applied: ${app.globalRound}\n'
                    'Client ID: ${app.clientId.substring(0, 8)}…'),
                const SizedBox(height: 6),
                Text('Privacy: only model weights and accuracy numbers are sent. Voice, text and corrections never leave your phone.',
                    style: TextStyle(color: cs.outline, fontSize: 12)),
              ]),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _url,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(labelText: 'Federated server URL', hintText: 'https://your-server:8080', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _key,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'Server API key', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _busy ? null : _sync,
            icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.sync),
            label: Text(_busy ? 'Training & syncing…' : 'Train locally & join federated round'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(onPressed: _busy ? null : _loadStatus, icon: const Icon(Icons.monitor_heart_outlined), label: const Text('Refresh training monitor')),
          const SizedBox(height: 6),
          Text(app.lastSyncMessage, style: TextStyle(color: cs.outline)),
          const Divider(height: 28),
          Text('Training monitor (server)', style: Theme.of(context).textTheme.titleMedium),
          if (_statusErr != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_statusErr!, style: TextStyle(color: cs.error))),
          if (_status != null) ...[
            const SizedBox(height: 6),
            Text('Completed rounds: ${_status!['round']}   •   Pending updates: ${_status!['pending']}/${_status!['min_clients']}\n'
                'Registered clients: ${_status!['registered_clients']}   •   Active (5 min): ${_status!['active_clients_5min']}'),
            const SizedBox(height: 8),
            if (hist.isEmpty) const Text('No round finished yet.'),
            for (final h in hist.reversed.take(10))
              Card(
                child: ListTile(
                  dense: true,
                  title: Text('Round ${h['round']} • ${h['clients']} client(s) • ${h['total_examples']} examples'),
                  subtitle: Text('Accuracy ${_pct(h['acc_before'])} → ${_pct(h['acc_after'])}   Loss ${h['loss_before'] ?? '-'} → ${h['loss_after'] ?? '-'}\n${h['time']}'),
                ),
              ),
          ],
        ],
      ),
    );
  }

  String _pct(dynamic v) => v == null ? '-' : '${((v as num) * 100).toStringAsFixed(1)}%';
}
