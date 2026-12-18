import 'package:flutter_test/flutter_test.dart';
import 'package:photo_cleaner/core/models.dart';
import 'package:photo_cleaner/core/refresh_policy.dart';
import 'package:photo_cleaner/core/selection.dart';

PhotoFeatures f(String id) => PhotoFeatures(id: id, width: 1, height: 1, fileSize: 1, created: DateTime(2026));

void main() {
  test('first results after 120 items, then less and less often', () {
    final p = RefreshPolicy();
    expect(p.shouldRefresh(80), isFalse);
    expect(p.shouldRefresh(120), isTrue);
    p.refreshed(120);
    expect(p.shouldRefresh(300), isFalse); // step at least 200
    expect(p.shouldRefresh(320), isTrue);
    p.refreshed(4000);
    expect(p.shouldRefresh(5999), isFalse); // step grows to 2000 (capped)
    expect(p.shouldRefresh(6000), isTrue);
    p.reset();
    expect(p.shouldRefresh(120), isTrue);
  });

  test('when groups change mid-scan, no group is left fully marked', () {
    final feats = {for (final id in ['a', 'b', 'c', 'd']) id: f(id)};
    final s = Selection();
    final early = PhotoGroup(kind: GroupKind.near, ids: ['a', 'b', 'c'], suggestedKeepId: 'a');
    s.markAllButSuggested(early, feats); // b, c marked
    // Later the scan regroups: 'a' turned out to belong elsewhere.
    final later = PhotoGroup(kind: GroupKind.near, ids: ['b', 'c'], suggestedKeepId: 'c');
    final unmarked = s.repairGroups([later]);
    expect(unmarked, ['c']);
    expect(s.marked, {'b'});
  });

  test('repair leaves healthy groups alone', () {
    final feats = {for (final id in ['a', 'b']) id: f(id)};
    final s = Selection();
    final g = PhotoGroup(kind: GroupKind.near, ids: ['a', 'b'], suggestedKeepId: 'a');
    s.markAllButSuggested(g, feats);
    expect(s.repairGroups([g]), isEmpty);
    expect(s.marked, {'b'});
  });
}
