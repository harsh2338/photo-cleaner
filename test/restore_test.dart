import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:photo_cleaner/app_state.dart';
import 'package:photo_cleaner/core/models.dart';
import 'package:photo_cleaner/core/sorting.dart';
import 'package:photo_manager/photo_manager.dart';

import 'fakes.dart';

void main() {
  test('results and marks come back after a restart, re-checked against the library', () async {
    final dir = await Directory.systemTemp.createTemp();
    final lib = FakeLibrary(40);
    final a = AppState(library: lib, embedder: FakeEmbedder());
    await a.initStorage(dir);
    a.chosenKinds
      ..clear()
      ..add(GroupKind.near);
    await a.scan();
    expect(a.groups.length, 20);
    final g0 = a.groups.firstWhere((g) => g.ids.contains('p0'));
    final g1 = a.groups.firstWhere((g) => g.ids.contains('p2'));
    a.markAllButSuggested(g0);
    a.markAllButSuggested(g1);
    a.setSort(SortMode.newest);
    final marked = a.selection.marked;
    expect(marked.length, 2);
    await a.persistNow();
    a.dispose();

    // "Restart": a new app state; one photo of group g1 was deleted elsewhere.
    final deleted = g1.ids.first;
    final b = AppState(library: lib, embedder: FakeEmbedder())
      ..assetLookup = (id) async =>
          id == deleted ? null : AssetEntity(id: id, typeInt: 1, width: 64, height: 48);
    await b.initStorage(dir);
    expect(await b.restoreResults(), isTrue);
    expect(b.hasResults, isTrue);
    expect(b.groups.length, 19); // g1 now has one item left, so it's gone
    expect(b.selection.marked, marked.where((id) => g0.ids.contains(id)).toSet());
    expect(b.sortMode, SortMode.newest);
    expect(b.restoredFrom, isNotNull);

    // Quiet re-check: results stay on screen the whole time, marks are kept.
    final sizes = <int>[];
    b.addListener(() => sizes.add(b.groups.length));
    expect(await b.scan(quiet: true), isTrue);
    expect(sizes.where((n) => n < 19), isEmpty);
    expect(b.selection.marked, marked.where((id) => g0.ids.contains(id)).toSet());
    expect(b.restoredFrom, isNull);
    b.dispose();
  });

  test('nothing saved means nothing restored', () async {
    final dir = await Directory.systemTemp.createTemp();
    final s = AppState(library: FakeLibrary(2), embedder: FakeEmbedder());
    await s.initStorage(dir);
    expect(await s.restoreResults(), isFalse);
    expect(s.hasResults, isFalse);
  });

  test('after updating from a version without saved results, a quiet scan rebuilds them from the cache', () async {
    final dir = await Directory.systemTemp.createTemp();
    final old = AppState(library: FakeLibrary(40), embedder: FakeEmbedder());
    await old.initStorage(dir);
    old.chosenKinds
      ..clear()
      ..add(GroupKind.near);
    await old.scan();
    old.dispose();
    File('${dir.path}/results.json').deleteSync(); // the old version never wrote this

    final emb = CountingEmbedder();
    final s = AppState(library: FakeLibrary(40), embedder: emb);
    await s.initStorage(dir);
    expect(await s.restoreResults(), isFalse);
    expect(await s.scan(quiet: true), isTrue);
    expect(s.groups.length, 20);
    expect(s.hasResults, isTrue);
    expect(emb.calls, 0); // nothing re-analysed
    s.dispose();
  });
}
