import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:photo_cleaner/app_state.dart';
import 'package:photo_cleaner/core/models.dart';

import 'fakes.dart';

void main() {
  test('results appear while the scan is still running, newest first, and the scan completes', () async {
    final dir = await Directory.systemTemp.createTemp();
    final s = AppState(library: FakeLibrary(400), embedder: FakeEmbedder());
    await s.initStorage(dir);
    s.chosenKinds
      ..clear()
      ..add(GroupKind.near);

    int? doneAtFirstResults;
    Set<String>? firstGroupIds;
    s.addListener(() {
      if (doneAtFirstResults == null && s.groups.isNotEmpty) {
        doneAtFirstResults = s.done;
        firstGroupIds = {for (final g in s.groups) ...g.ids};
      }
    });

    final ok = await s.scan();
    expect(ok, isTrue);
    expect(s.scanFinished, isTrue);
    expect(doneAtFirstResults, isNotNull);
    expect(doneAtFirstResults!, lessThan(400));
    expect(firstGroupIds!.every((id) => int.parse(id.substring(1)) < doneAtFirstResults!), isTrue);
    expect(s.groups.length, 200);
    expect(s.selection.marked, isEmpty);
  });

  test('a second scan reuses the cache', () async {
    final dir = await Directory.systemTemp.createTemp();
    final emb = CountingEmbedder();
    final s = AppState(library: FakeLibrary(60), embedder: emb);
    await s.initStorage(dir);
    await s.scan();
    final first = emb.calls;
    await s.scan();
    expect(first, greaterThan(0));
    expect(emb.calls, first);
    expect(s.groups.length, 30);
  });
}

