import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:photo_cleaner/core/grouping.dart';
import 'package:photo_cleaner/core/models.dart';

final t0 = DateTime(2026, 1, 1, 12);

/// Unit vector in 2 used dims at [angleDeg]; cos between two = cos(Δangle).
Float32List vec(double angleDeg) {
  final v = Float32List(8);
  final r = angleDeg * math.pi / 180;
  v[0] = math.cos(r);
  v[1] = math.sin(r);
  return v;
}

double angleFor(double cos) => math.acos(cos) * 180 / math.pi;

PhotoFeatures p(String id,
        {double angle = 0,
        int secs = 0,
        String? sha,
        int w = 100,
        int h = 100,
        double sharp = 1,
        int size = 1000,
        bool fav = false,
        int? dhash,
        bool emb = true,
        bool video = false,
        int dur = 0}) =>
    PhotoFeatures(
        id: id,
        width: w,
        height: h,
        fileSize: size,
        created: t0.add(Duration(seconds: secs)),
        favorite: fav,
        sha: sha,
        dhash: dhash,
        sharpness: sharp,
        emb: emb ? vec(angle) : null,
        isVideo: video,
        durationSec: dur);

const all = {GroupKind.exact, GroupKind.near, GroupKind.scene};

void main() {
  test('groupsEmptyLibrary', () {
    expect(buildGroups([], all), isEmpty);
    expect(buildGroups([p('a')], all), isEmpty);
  });

  test('exact copies grouped by sha, oldest suggested', () {
    final g = buildGroups([
      p('new', sha: 'x', secs: 50, emb: false),
      p('old', sha: 'x', secs: 0, emb: false),
      p('other', sha: 'y', emb: false),
    ], {GroupKind.exact});
    expect(g, hasLength(1));
    expect(g.single.kind, GroupKind.exact);
    expect(g.single.ids.toSet(), {'new', 'old'});
    expect(g.single.suggestedKeepId, 'old');
  });

  test('burst within 10s at cos 0.89 is a near copy; 1 hour apart is not', () {
    final a = angleFor(0.89);
    expect(buildGroups([p('a'), p('b', angle: a, secs: 5)], {GroupKind.near}), hasLength(1));
    expect(buildGroups([p('a'), p('b', angle: a, secs: 3600)], {GroupKind.near}), isEmpty);
  });

  test('cos 0.92 with close dHash is near; with far dHash is not', () {
    final a = angleFor(0.92);
    expect(
        buildGroups([p('a', dhash: 0), p('b', angle: a, secs: 999, dhash: 0x3FF)], {GroupKind.near}),
        hasLength(1));
    expect(
        buildGroups([p('a', dhash: 0), p('b', angle: a, secs: 999, dhash: 0xFFFFFF)], {GroupKind.near}),
        isEmpty);
  });

  test('heavily recompressed copy (cos 0.85) with near-identical dHash is a near copy', () {
    final a = angleFor(0.85);
    expect(
        buildGroups([p('a', dhash: 0), p('b', angle: a, secs: 9999, dhash: 0x7)], {GroupKind.near}),
        hasLength(1));
  });

  test('cos 0.85 is same scene, not near copy', () {
    final a = angleFor(0.85);
    final photos = [p('a'), p('b', angle: a, secs: 999)];
    expect(buildGroups(photos, {GroupKind.near}), isEmpty);
    final g = buildGroups(photos, all);
    expect(g.single.kind, GroupKind.scene);
  });

  test('scene leader clustering does not chain', () {
    // A~B (30deg, cos .866), B~C, but A vs C is 60deg (cos .5).
    final g = buildGroups(
        [p('A', angle: 0, secs: 0), p('B', angle: 30, secs: 1000), p('C', angle: 60, secs: 2000)],
        {GroupKind.scene});
    expect(g, hasLength(1));
    expect(g.single.ids, ['A', 'B']);
  });

  test('photoInOneGroupOnly: exact copies fold into a near group', () {
    final a = angleFor(0.97);
    final g = buildGroups([
      p('a1', sha: 's'),
      p('a2', sha: 's', secs: 100),
      p('b', angle: a, secs: 5000),
      p('c', angle: -40, secs: 9000),
      p('d', angle: -40 - angleFor(0.85), secs: 9100),
    ], all);
    final seen = <String>[];
    for (final x in g) {
      seen.addAll(x.ids);
    }
    expect(seen.length, seen.toSet().length);
    final near = g.firstWhere((x) => x.kind == GroupKind.near);
    expect(near.ids.toSet(), {'a1', 'a2', 'b'});
    expect(g.firstWhere((x) => x.kind == GroupKind.scene).ids.toSet(), {'c', 'd'});
    expect(g.where((x) => x.kind == GroupKind.exact), isEmpty);
  });

  test('keeper prefers more pixels, then sharpness', () {
    final g = buildGroups([
      p('small', w: 100, h: 100, sharp: 10),
      p('big', w: 400, h: 300, sharp: 1, secs: 1),
    ], {GroupKind.near});
    expect(g.single.suggestedKeepId, 'big');
    final g2 = buildGroups([
      p('blurry', sharp: 1),
      p('sharp', sharp: 50, secs: 1),
    ], {GroupKind.near});
    expect(g2.single.suggestedKeepId, 'sharp');
  });

  test('videos match videos of about the same length, never photos', () {
    expect(buildGroups([p('v1', video: true, dur: 30), p('v2', video: true, dur: 31, secs: 999)], {GroupKind.near}),
        hasLength(1));
    expect(buildGroups([p('v1', video: true, dur: 30), p('v2', video: true, dur: 45, secs: 999)], {GroupKind.near}),
        isEmpty);
    expect(buildGroups([p('v1', video: true, dur: 30), p('photo', secs: 999)], all), isEmpty);
  });

  test('videos are never put in same-scene groups', () {
    final a = angleFor(0.85);
    expect(buildGroups([p('v1', video: true, dur: 30), p('v2', angle: a, video: true, dur: 30, secs: 999)], all),
        isEmpty);
  });

  test('balanced row split covers every row once with similar work', () {
    final r = balancedRows(1000, 8);
    expect(r.first.$1, 0);
    expect(r.last.$2, 1000);
    for (var i = 1; i < r.length; i++) {
      expect(r[i].$1, r[i - 1].$2);
    }
    int work((int, int) x) => [for (var i = x.$1; i < x.$2; i++) 1000 - 1 - i].fold(0, (a, b) => a + b);
    final w = r.map(work).toList();
    expect(w.reduce((a, b) => a > b ? a : b) / w.reduce((a, b) => a < b ? a : b), lessThan(1.2));
  });

  test('parallel grouping gives exactly the same groups as the plain version', () async {
    final rnd = math.Random(7);
    final photos = <PhotoFeatures>[];
    for (var i = 0; i < 600; i++) {
      final base = rnd.nextInt(150) * 2.4; // clusters of similar angles
      photos.add(p('x$i', angle: base + rnd.nextDouble() * 6, secs: rnd.nextInt(100000), dhash: rnd.nextInt(1 << 20),
          sha: i % 50 == 0 ? 'dup' : null, video: i % 7 == 0, dur: i % 7 == 0 ? 10 + rnd.nextInt(3) : 0));
    }
    String sig(List<PhotoGroup> g) => ([for (final x in g) '${x.kind.name}:${([...x.ids]..sort()).join(",")}:${x.suggestedKeepId}']..sort()).join('|');
    final plain = buildGroups(photos, all);
    final progress = <double>[];
    final par = await buildGroupsParallel(photos, all, workers: 3, onProgress: progress.add);
    expect(sig(par), sig(plain));
    expect(plain, isNotEmpty);
    expect(progress.last, 1);
    for (var i = 1; i < progress.length; i++) {
      expect(progress[i], greaterThanOrEqualTo(progress[i - 1]));
    }
  });
}
