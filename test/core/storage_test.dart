import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:photo_cleaner/core/feature_cache.dart';
import 'package:photo_cleaner/core/history.dart';

void main() {
  test('feature cache round-trips', () async {
    final dir = await Directory.systemTemp.createTemp();
    final c = FeatureCache(File('${dir.path}/c.bin'));
    c.entries['a/1'] = CachedFeatures(
        modified: 123, dhash: -5, sharpness: 2.5, emb: Float32List.fromList([0.5, -0.25]), sha: 'f' * 64);
    c.entries['b'] = CachedFeatures(modified: 7);
    await c.save();
    final c2 = FeatureCache(c.file);
    await c2.load();
    expect(c2.entries.length, 2);
    final a = c2.entries['a/1']!;
    expect(a.modified, 123);
    expect(a.dhash, -5);
    expect(a.sharpness, 2.5);
    expect(a.emb, [0.5, -0.25]);
    expect(a.sha, 'f' * 64);
    expect(c2.entries['b']!.emb, isNull);
  });

  test('damaged cache loads as empty', () async {
    final dir = await Directory.systemTemp.createTemp();
    final f = File('${dir.path}/c.bin')..writeAsBytesSync([0x50, 0x43, 0x43, 0x31, 0, 0, 0, 9, 1]);
    final c = FeatureCache(f);
    await c.load();
    expect(c.entries, isEmpty);
  });

  test('history persists newest first', () async {
    final dir = await Directory.systemTemp.createTemp();
    final h = HistoryLog(File('${dir.path}/h.json'));
    await h.add(HistoryEntry(time: DateTime(2026, 1, 1), ids: ['a'], bytes: 10, notMoved: 0));
    await h.add(HistoryEntry(time: DateTime(2026, 1, 2), ids: ['b', 'c'], bytes: 20, notMoved: 1));
    final h2 = HistoryLog(h.file);
    await h2.load();
    expect(h2.entries.map((e) => e.ids.length), [2, 1]);
  });
}
