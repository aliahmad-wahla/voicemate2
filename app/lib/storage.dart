import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Local storage (FR-05). Everything stays in the app-private SQLite database.
class CommandRecord {
  final int id;
  final String text;
  final String predicted;
  final String finalIntent;
  final bool corrected;
  final int ts;
  CommandRecord(this.id, this.text, this.predicted, this.finalIntent, this.corrected, this.ts);
}

class Storage {
  late Database _db;

  Future<void> init() async {
    _db = await openDatabase(
      p.join(await getDatabasesPath(), 'voicemate.db'),
      version: 1,
      onCreate: (db, v) async {
        await db.execute('CREATE TABLE commands('
            'id INTEGER PRIMARY KEY AUTOINCREMENT, text TEXT NOT NULL, '
            'predicted TEXT NOT NULL, final_intent TEXT NOT NULL, '
            'corrected INTEGER NOT NULL, ts INTEGER NOT NULL)');
        await db.execute('CREATE TABLE kv(k TEXT PRIMARY KEY, v TEXT NOT NULL)');
      },
    );
  }

  Future<void> addCommand(String text, String predicted, String finalIntent, bool corrected) async {
    await _db.insert('commands', {
      'text': text,
      'predicted': predicted,
      'final_intent': finalIntent,
      'corrected': corrected ? 1 : 0,
      'ts': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<List<CommandRecord>> commands() async {
    final rows = await _db.query('commands', orderBy: 'id DESC');
    return rows
        .map((r) => CommandRecord(r['id'] as int, r['text'] as String, r['predicted'] as String,
            r['final_intent'] as String, (r['corrected'] as int) == 1, r['ts'] as int))
        .toList();
  }

  Future<void> deleteCommand(int id) => _db.delete('commands', where: 'id = ?', whereArgs: [id]);
  Future<void> clearCommands() => _db.delete('commands');

  Future<String?> getKv(String k) async {
    final r = await _db.query('kv', where: 'k = ?', whereArgs: [k]);
    return r.isEmpty ? null : r.first['v'] as String;
  }

  Future<void> setKv(String k, String v) =>
      _db.insert('kv', {'k': k, 'v': v}, conflictAlgorithm: ConflictAlgorithm.replace);
}
