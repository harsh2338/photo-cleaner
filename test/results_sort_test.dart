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
}
