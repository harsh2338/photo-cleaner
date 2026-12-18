import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_cleaner/app_state.dart';
import 'package:photo_cleaner/core/models.dart';
import 'package:photo_cleaner/ui/home_screen.dart';
import 'package:photo_manager/photo_manager.dart';

void main() {
  testWidgets('home shows three scan options and disables Scan when none ticked', (tester) async {
    tester.view.physicalSize = const Size(1080, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final state = AppState()
      ..ready = true
      ..permission = PermissionState.authorized;
    await tester.pumpWidget(MaterialApp(home: HomeScreen(state: state)));
    expect(find.text('Exact copies'), findsOneWidget);
    expect(find.text('Near copies'), findsOneWidget);
    expect(find.text('Same scene'), findsOneWidget);
    // Same scene is opt-in.
    expect(state.chosenKinds, {GroupKind.exact, GroupKind.near});

    state.toggleKind(GroupKind.exact);
    state.toggleKind(GroupKind.near);
    await tester.pump();
    final scan = tester.widget<FilledButton>(find.ancestor(of: find.text('Scan'), matching: find.byWidgetPredicate((w) => w is FilledButton)));
    expect(scan.onPressed, isNull);
    expect(find.text('Tick at least one option above.'), findsOneWidget);
  });

  testWidgets('permission gate explains privacy when access not granted', (tester) async {
    final state = AppState()
      ..ready = true
      ..permission = PermissionState.denied;
    await tester.pumpWidget(MaterialApp(home: HomeScreen(state: state)));
    expect(find.text('Allow access'), findsOneWidget);
    expect(find.textContaining('no internet access'), findsOneWidget);
    expect(find.text('Open Settings'), findsOneWidget);
  });

  testWidgets('results stay one tap away while a scan runs, and progress reads clearly', (tester) async {
    tester.view.physicalSize = const Size(1080, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final state = AppState()
      ..ready = true
      ..permission = PermissionState.authorized
      ..hasResults = true
      ..scanning = true
      ..stage = 'Grouping similar items…'
      ..done = 45
      ..total = 100
      ..progressIsPercent = true
      ..groups = [PhotoGroup(kind: GroupKind.near, ids: ['a', 'b'], suggestedKeepId: 'a')];
    await tester.pumpWidget(MaterialApp(home: HomeScreen(state: state)));
    expect(find.text('View results (1 group)'), findsOneWidget);
    expect(find.text('Grouping similar items… 45%'), findsOneWidget);
    expect(find.textContaining('of 100'), findsNothing);
  });
}
