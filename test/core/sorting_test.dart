import 'package:flutter_test/flutter_test.dart';
import 'package:photo_cleaner/core/models.dart';
import 'package:photo_cleaner/core/selection.dart';
import 'package:photo_cleaner/core/sorting.dart';

PhotoFeatures f(String id, int size, {int day = 1, bool video = false, bool fav = false}) => PhotoFeatures(
    id: id, width: 10, height: 10, fileSize: size, created: DateTime(2026, 1, day), isVideo: video, favorite: fav);

void main() {
  final feats = {
    for (final x in [
      f('a1', 5), f('a2', 4), // small photo group, frees 4
      f('b1', 100), f('b2', 90, fav: true), f('b3', 3), // biggest file, but favourite protected: frees 3
      f('v1', 500, video: true, day: 3), f('v2', 400, video: true, day: 3), // video group frees 400
      f('c1', 10, day: 9), f('c2', 10, day: 9), f('c3', 10, day: 9), // newest, most items, frees 20
    ])
      x.id: x
  };
  final a = PhotoGroup(kind: GroupKind.near, ids: ['a1', 'a2'], suggestedKeepId: 'a1');
  final b = PhotoGroup(kind: GroupKind.near, ids: ['b1', 'b2', 'b3'], suggestedKeepId: 'b1');
  final v = PhotoGroup(kind: GroupKind.near, ids: ['v1', 'v2'], suggestedKeepId: 'v1');
  final c = PhotoGroup(kind: GroupKind.exact, ids: ['c1', 'c2', 'c3'], suggestedKeepId: 'c1');
  final groups = [a, b, v, c];

  test('reclaimable bytes skip the keeper and favourites', () {
    expect(reclaimableBytes(b, feats), 3);
    expect(reclaimableBytes(v, feats), 400);
  });

  test('most space to free', () {
    expect(sortAndFilter(groups, feats, SortMode.mostSpace), [v, c, a, b]);
  });

  test('largest file first', () {
    expect(sortAndFilter(groups, feats, SortMode.largestFile), [v, b, c, a]);
  });

  test('newest first and most items', () {
    expect(sortAndFilter(groups, feats, SortMode.newest).first, c);
    expect(sortAndFilter(groups, feats, SortMode.mostItems).take(2).toSet(), {b, c});
  });

  test('filter videos / photos', () {
    expect(sortAndFilter(groups, feats, SortMode.mostSpace, filter: MediaFilter.videos), [v]);
    expect(sortAndFilter(groups, feats, SortMode.mostSpace, filter: MediaFilter.photos), [c, a, b]);
  });

  test('sorting never changes marks or the groups', () {
    final s = Selection()..markAllButSuggested(c, feats);
    final before = s.marked;
    for (final m in SortMode.values) {
      sortAndFilter(groups, feats, m);
    }
    expect(s.marked, before);
    expect(groups, [a, b, v, c]);
  });

  test('items inside a group: largest first for size sorts, oldest first otherwise', () {
    expect(orderedIds(b, feats, SortMode.largestFile), ['b1', 'b2', 'b3']);
    expect(orderedIds(PhotoGroup(kind: GroupKind.near, ids: ['c1', 'a1'], suggestedKeepId: 'a1'), feats, SortMode.newest),
        ['a1', 'c1']);
  });
}
