import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_cleaner/app_state.dart';
import 'package:photo_cleaner/core/models.dart';
import 'package:photo_cleaner/core/sorting.dart';
import 'package:photo_cleaner/ui/results_screen.dart';

PhotoFeatures f(String id, int size, {bool video = false}) => PhotoFeatures(
    id: id, width: 10, height: 10, fileSize: size, created: DateTime(2026), isVideo: video, durationSec: 12);

void main() {
  testWidgets('sorting by size puts the biggest saving first and keeps marks', (tester) async {
    tester.view.physicalSize = const Size(1080, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = AppState()
      ..ready = true
      ..hasResults = true
      ..scannedKinds = {GroupKind.near};
    for (final x in [f('p1', 1000), f('p2', 1000), f('v1', 900000000, video: true), f('v2', 800000000, video: true)]) {
      s.features[x.id] = x;
    }
    final small = PhotoGroup(kind: GroupKind.near, ids: ['p1', 'p2'], suggestedKeepId: 'p1');
    final big = PhotoGroup(kind: GroupKind.near, ids: ['v1', 'v2'], suggestedKeepId: 'v1');
    s.groups = [small, big];
    s.markAllButSuggested(small);
    s.setSort(SortMode.newest);
    expect(s.visibleGroups(GroupKind.near).first, small);
    s.setSort(SortMode.mostSpace);
    expect(s.visibleGroups(GroupKind.near).first, big);
    expect(s.selection.marked, {'p2'});

    await tester.pumpWidget(MaterialApp(home: ResultsScreen(state: s)));
    expect(find.textContaining('up to 762.9 MB'), findsOneWidget);
    expect(find.text('Videos'), findsOneWidget); // filter chips appear when videos are present
    await tester.tap(find.text('Videos'));
    await tester.pump();
    expect(s.visibleGroups(GroupKind.near), [big]);
    expect(find.text('0:12'), findsNWidgets(2));
  });

  testWidgets('mark all except star across the list asks first and never marks keepers or favourites', (tester) async {
    tester.view.physicalSize = const Size(1080, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = AppState()
      ..ready = true
      ..hasResults = true
      ..scanFinished = true
      ..scannedKinds = {GroupKind.near};
    for (final x in [f('a1', 10), f('a2', 10), f('b1', 10), f('b2', 10), f('b3', 10)]) {
      s.features[x.id] = x;
    }
    s.features['fav'] = PhotoFeatures(id: 'fav', width: 1, height: 1, fileSize: 5, created: DateTime(2026), favorite: true);
    s.groups = [
      PhotoGroup(kind: GroupKind.near, ids: ['a1', 'a2'], suggestedKeepId: 'a1'),
      PhotoGroup(kind: GroupKind.near, ids: ['b1', 'b2', 'b3', 'fav'], suggestedKeepId: 'b2'),
    ];
    await tester.pumpWidget(MaterialApp(home: ResultsScreen(state: s)));
    await tester.tap(find.text('Mark all except ★ in 2 groups'));
    await tester.pumpAndSettle();
    expect(find.text('Mark 3 items?'), findsOneWidget);
    expect(s.selection.marked, isEmpty); // nothing until confirmed
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(s.selection.marked, isEmpty);

    await tester.tap(find.text('Mark all except ★ in 2 groups'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mark 3 items'));
    await tester.pumpAndSettle();
    expect(s.selection.marked, {'a2', 'b1', 'b3'});
    await tester.tap(find.text('Clear all marks here'));
    await tester.pump();
    expect(s.selection.marked, isEmpty);
  });
}
