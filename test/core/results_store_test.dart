import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:photo_cleaner/core/models.dart';
import 'package:photo_cleaner/core/results_store.dart';

PhotoFeatures f(String id, {bool fav = false, bool video = false}) => PhotoFeatures(
    id: id, width: 4, height: 3, fileSize: 100, created: DateTime(2026, 5, 1), favorite: fav, isVideo: video, durationSec: video ? 9 : 0);

SavedResults sample() => SavedResults(
      savedAt: DateTime(2026, 12, 18),
      kinds: {GroupKind.exact, GroupKind.near},
      includeVideos: true,
      complete: true,
      itemsScanned: 500,
      groups: [
        PhotoGroup(kind: GroupKind.near, ids: ['a', 'b', 'c'], suggestedKeepId: 'a'),
        PhotoGroup(kind: GroupKind.exact, ids: ['v1', 'v2'], suggestedKeepId: 'v1'),
      ],
      items: {for (final x in [f('a'), f('b'), f('c'), f('v1', video: true), f('v2', video: true)]) x.id: x},
      marked: {'b', 'c', 'v2'},
      sort: 'mostSpace',
    );

void main() {
  test('results and marks survive a save and load', () async {
    final dir = await Directory.systemTemp.createTemp();
    final store = ResultsStore(File('${dir.path}/r.json'));
    await store.save(sample());
    final r = (await store.load())!;
    expect(r.groups.map((g) => g.ids), [['a', 'b', 'c'], ['v1', 'v2']]);
    expect(r.groups.first.suggestedKeepId, 'a');
    expect(r.marked, {'b', 'c', 'v2'});
    expect(r.items['v1']!.isVideo, isTrue);
    expect(r.items['v1']!.durationSec, 9);
    expect(r.kinds, {GroupKind.exact, GroupKind.near});
    expect(r.sort, 'mostSpace');
  });

  test('damaged file loads as nothing', () async {
    final dir = await Directory.systemTemp.createTemp();
    final file = File('${dir.path}/r.json')..writeAsStringSync('{"version":1, "groups": [');
    expect(await ResultsStore(file).load(), isNull);
  });

  test('reconcile drops items deleted elsewhere and groups left with one item', () {
    final r = reconcile(sample(), {'a': false, 'b': false, 'c': false, 'v1': false, 'v2': null});
    expect(r.groups.single.ids, ['a', 'b', 'c']);
    expect(r.marked, {'b', 'c'});
    expect(r.missing, 1);
  });

  test('reconcile unmarks new favourites and never leaves a group fully marked', () {
    final s = sample();
    // Keeper 'a' was deleted elsewhere, 'c' became a favourite.
    final r = reconcile(s, {'a': null, 'b': false, 'c': true, 'v1': false, 'v2': false});
    final g = r.groups.firstWhere((g) => g.kind == GroupKind.near);
    expect(g.ids, ['b', 'c']);
    expect(r.marked.contains('c'), isFalse);
    expect(g.ids.every(r.marked.contains), isFalse);
  });

  test('reconcile repairs a group whose only unmarked item vanished', () {
    final s = sample();
    final r = reconcile(s, {'a': null, 'b': false, 'c': false, 'v1': false, 'v2': false});
    final g = r.groups.firstWhere((g) => g.kind == GroupKind.near);
    expect(g.ids, ['b', 'c']);
    expect(g.ids.every(r.marked.contains), isFalse);
  });
}
