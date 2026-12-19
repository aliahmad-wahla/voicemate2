import 'package:flutter/material.dart';

import '../app_state.dart';
import '../storage.dart';

class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([app, app.tab]),
      builder: (context, _) => FutureBuilder<List<CommandRecord>>(
        future: app.storage.commands(),
        builder: (context, snap) {
          final items = snap.data ?? [];
          if (items.isEmpty) {
            return const Center(child: Text('No commands yet.\nSpeak or type one on the Assistant tab.', textAlign: TextAlign.center));
          }
          return Column(children: [
            Expanded(
              child: ListView.separated(
                itemCount: items.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (context, i) {
                  final c = items[i];
                  final d = DateTime.fromMillisecondsSinceEpoch(c.ts);
                  final when = '${d.day}/${d.month}/${d.year} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
                  return Dismissible(
                    key: ValueKey(c.id),
                    background: Container(color: Colors.red, alignment: Alignment.centerRight, padding: const EdgeInsets.only(right: 20), child: const Icon(Icons.delete, color: Colors.white)),
                    direction: DismissDirection.endToStart,
                    onDismissed: (_) async {
                      await app.storage.deleteCommand(c.id);
                      app.changed();
                    },
                    child: ListTile(
                      leading: Icon(c.corrected ? Icons.edit_note : Icons.check_circle_outline,
                          color: c.corrected ? Colors.orange : Colors.green),
                      title: Text(c.text),
                      subtitle: Text(c.corrected
                          ? 'Predicted: ${intentLabels[c.predicted] ?? c.predicted}\nCorrected to: ${intentLabels[c.finalIntent] ?? c.finalIntent}\n$when'
                          : '${intentLabels[c.finalIntent] ?? c.finalIntent}\n$when'),
                      isThreeLine: true,
                    ),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: TextButton.icon(
                icon: const Icon(Icons.delete_sweep),
                label: const Text('Clear all local history'),
                onPressed: () async {
                  await app.storage.clearCommands();
                  app.memory.clear();
                  app.changed();
                },
              ),
            ),
          ]);
        },
      ),
    );
  }
}
