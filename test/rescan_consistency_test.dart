import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:photo_cleaner/app_state.dart';
import 'package:photo_cleaner/core/models.dart';

import 'fakes.dart';

/// Harsh's report: tapping Scan again hides the previous results, sits at
/// "N of N, in progress" for a while, then shows the same results.
void main() {
  late AppState s;
  setUp(() async {
    final dir = await Directory.systemTemp.createTemp();
    s = AppState(library: FakeLibrary(300), embedder: FakeEmbedder());
    await s.initStorage(dir);
    s.chosenKinds
      ..clear()
      ..add(GroupKind.near);
    expect(await s.scan(), isTrue); // first scan fills the cache
    expect(s.groups.length, 150);
  });
  tearDown(() => s.dispose());

  test('a second scan keeps the previous results on screen until the new ones are ready', () async {
    final seen = <int>[];
    s.addListener(() => seen.add(s.groups.length));
    expect(await s.scan(), isTrue);
    expect(seen.where((n) => n < 150), isEmpty, reason: 'results were cleared mid-scan');
    expect(s.groups.length, 150);
  });

  test('progress never claims "all done" while work is still left', () async {
    final states = <(String, int, int, bool)>[];
    s.addListener(() => states.add((s.stage, s.done, s.total, s.scanning)));
    await s.scan();
    // Once done == total for the analysis, the next visible state must be a
    // different stage (grouping) with its own progress, or the end of the scan.
    final idx = states.indexWhere((x) => x.$4 && x.$3 > 0 && x.$2 == x.$3 && x.$1.startsWith('Analys'));
    if (idx >= 0) {
      final after = states.skip(idx + 1).where((x) => x.$4).toList();
      expect(after.any((x) => x.$1.startsWith('Grouping')), isTrue, reason: 'no grouping progress shown');
    }
  });
}
