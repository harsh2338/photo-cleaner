import 'dart:convert';
import 'dart:io';

class HistoryEntry {
  HistoryEntry({required this.time, required this.ids, required this.bytes, required this.notMoved});
  final DateTime time;
  final List<String> ids;
  final int bytes;
  final int notMoved;

  Map<String, Object> toJson() =>
      {'time': time.toIso8601String(), 'ids': ids, 'bytes': bytes, 'notMoved': notMoved};

  static HistoryEntry fromJson(Map<String, dynamic> j) => HistoryEntry(
      time: DateTime.parse(j['time'] as String),
      ids: (j['ids'] as List).cast<String>(),
      bytes: j['bytes'] as int,
      notMoved: (j['notMoved'] as int?) ?? 0);
}

/// Log of every batch moved to the trash (safety net 8). Stored privately on
/// the phone.
class HistoryLog {
  HistoryLog(this.file);
  final File file;
  final List<HistoryEntry> entries = [];

  Future<void> load() async {
    entries.clear();
    if (!await file.exists()) return;
    try {
      final list = jsonDecode(await file.readAsString()) as List;
      entries.addAll(list.map((e) => HistoryEntry.fromJson(e as Map<String, dynamic>)));
    } catch (_) {}
  }

  Future<void> add(HistoryEntry e) async {
    entries.insert(0, e);
    await file.writeAsString(jsonEncode([for (final x in entries) x.toJson()]), flush: true);
  }
}
