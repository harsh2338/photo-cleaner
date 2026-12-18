import 'package:flutter_test/flutter_test.dart';
import 'package:photo_cleaner/core/models.dart';
import 'package:photo_cleaner/core/selection.dart';

PhotoFeatures f(String id, {bool fav = false}) => PhotoFeatures(
    id: id, width: 1, height: 1, fileSize: 100, created: DateTime(2026), favorite: fav);

void main() {
  final feats = {for (final x in [f('a'), f('b'), f('c'), f('fav', fav: true)]) x.id: x};
  PhotoGroup g(List<String> ids, [String keep = 'a']) =>
      PhotoGroup(kind: GroupKind.near, ids: ids, suggestedKeepId: keep);

  test('nothing is marked initially', () {
    expect(Selection().marked, isEmpty);
  });

  test('cannot mark the last unmarked photo in a group', () {
    final s = Selection();
    final grp = g(['a', 'b']);
    expect(s.toggle(grp, 'a', feats), MarkResult.marked);
    expect(s.toggle(grp, 'b', feats), MarkResult.lastInGroup);
    expect(s.marked, {'a'});
  });

  test('cannot mark a favourite', () {
    final s = Selection();
    expect(s.toggle(g(['a', 'fav']), 'fav', feats), MarkResult.favorite);
    expect(s.marked, isEmpty);
  });

  test('unknown photo cannot be marked', () {
    expect(Selection().toggle(g(['a', 'zz']), 'zz', feats), MarkResult.favorite);
  });

  test('markAllButSuggested skips keeper and favourites', () {
    final s = Selection();
    final n = s.markAllButSuggested(g(['a', 'b', 'c', 'fav'], 'a'), feats);
    expect(n, 2);
    expect(s.marked, {'b', 'c'});
    expect(s.markedBytes(feats), 200);
  });

  test('markAllButSuggested never empties a group even if keeper was unmarked by user', () {
    final s = Selection();
    final grp = g(['a', 'b'], 'a');
    s.markAllButSuggested(grp, feats);
    expect(s.toggle(grp, 'a', feats), MarkResult.lastInGroup);
  });

  test('keepAll clears marks and dismisses the group', () {
    final s = Selection();
    final grp = g(['a', 'b', 'c']);
    s.markAllButSuggested(grp, feats);
    s.keepAll(grp);
    expect(s.marked, isEmpty);
    expect(s.dismissedGroups, contains(grp.key));
  });
}
