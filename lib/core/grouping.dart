import 'dart:isolate';
import 'dart:typed_data';

import 'models.dart';
import 'similarity.dart';
import 'hashing.dart';
import 'thresholds.dart';

class _UnionFind {
  _UnionFind(int n) : _p = List<int>.generate(n, (i) => i);
  final List<int> _p;
  int find(int x) {
    while (_p[x] != x) {
      _p[x] = _p[_p[x]];
      x = _p[x];
    }
    return x;
  }

  void union(int a, int b) {
    final ra = find(a), rb = find(b);
    if (ra != rb) _p[rb] = ra;
  }
}

/// Photos never match videos, and videos must be about the same length.
bool _compatible(PhotoFeatures a, PhotoFeatures b) {
  if (a.isVideo != b.isVideo) return false;
  if (a.isVideo && (a.durationSec - b.durationSec).abs() > Thresholds.videoMaxDurationDiffSec) {
    return false;
  }
  return true;
}

/// The near-copy rules (spec, "Matching"), given the two items' cosine [c].
bool _nearGivenCos(PhotoFeatures a, PhotoFeatures b, double c) {
  if (c >= Thresholds.nearCosStrong) return true;
  if (c < Thresholds.nearCosTightHash) return false; // lowest threshold of any rule
  final ha = a.dhash, hb = b.dhash;
  final ham = (ha != null && hb != null) ? hamming(ha, hb) : 64;
  if (c >= Thresholds.nearCosWithHash && ham <= Thresholds.nearMaxHamming) return true;
  if (ham <= Thresholds.nearTightHamming) return true; // c >= nearCosTightHash here
  if (c >= Thresholds.nearCosBurst && a.created.difference(b.created).abs() <= Thresholds.burstWindow) {
    return true;
  }
  return false;
}

/// True when two photos count as near copies (spec, "Matching").
bool isNearCopy(PhotoFeatures a, PhotoFeatures b) {
  final ea = a.emb, eb = b.emb;
  if (ea == null || eb == null || !_compatible(a, b)) return false;
  return _nearGivenCos(a, b, cosine(ea, eb));
}

/// SIMD view of an embedding (4 floats per lane), for fast dot products.
Float32x4List simdView(Float32List e) {
  if (e.length % 4 != 0) {
    final padded = Float32List(((e.length + 3) ~/ 4) * 4)..setAll(0, e);
    return Float32x4List.view(padded.buffer);
  }
  if (e.offsetInBytes % 16 == 0) return Float32x4List.view(e.buffer, e.offsetInBytes, e.length ~/ 4);
  return Float32x4List.view(Float32List.fromList(e).buffer);
}

double dot4(Float32x4List a, Float32x4List b) {
  var acc = Float32x4.zero();
  for (var k = 0; k < a.length; k++) {
    acc += a[k] * b[k];
  }
  return acc.x + acc.y + acc.z + acc.w;
}

/// Near-copy pairs among [reps] for rows [start, end): a flat list
/// [i0, j0, i1, j1, ...] with i < j. Pure, so it can run in any isolate.
Int32List nearPairs(List<PhotoFeatures> reps, int start, int end) {
  final v = [for (final p in reps) simdView(p.emb!)];
  final out = <int>[];
  for (var i = start; i < end; i++) {
    final a = reps[i], va = v[i];
    for (var j = i + 1; j < reps.length; j++) {
      final b = reps[j];
      if (!_compatible(a, b)) continue;
      final c = dot4(va, v[j]);
      if (c >= Thresholds.nearCosTightHash && _nearGivenCos(a, b, c)) {
        out
          ..add(i)
          ..add(j);
      }
    }
  }
  return Int32List.fromList(out);
}

/// Splits rows 0..n into [parts] ranges with about equal pair counts.
List<(int, int)> balancedRows(int n, int parts) {
  if (n <= 1) return [(0, n)];
  final total = n * (n - 1) / 2;
  final out = <(int, int)>[];
  var start = 0;
  var acc = 0.0;
  for (var i = 0; i < n; i++) {
    acc += n - 1 - i;
    if (acc >= total * (out.length + 1) / parts && out.length < parts - 1) {
      out.add((start, i + 1));
      start = i + 1;
    }
  }
  out.add((start, n));
  return [for (final r in out) if (r.$2 > r.$1) r];
}

/// Suggested photo to keep: a suggestion only, the user decides.
String suggestKeeper(GroupKind kind, List<PhotoFeatures> photos) {
  int byAge(PhotoFeatures a, PhotoFeatures b) => a.created.compareTo(b.created);
  if (kind == GroupKind.exact) {
    return ([...photos]..sort(byAge)).first.id;
  }
  var maxSharp = 0.0;
  for (final p in photos) {
    if (p.sharpness > maxSharp) maxSharp = p.sharpness;
  }
  double score(PhotoFeatures p) =>
      p.pixels * (1 + (maxSharp > 0 ? p.sharpness / maxSharp : 0));
  final sorted = [...photos]
    ..sort((a, b) {
      final s = score(b).compareTo(score(a));
      if (s != 0) return s;
      final f = b.fileSize.compareTo(a.fileSize);
      if (f != 0) return f;
      return byAge(a, b);
    });
  return sorted.first.id;
}

class _Plan {
  _Plan(this.exactMembers, this.reps);

  /// Exact-copy representative id -> all members (oldest first).
  final Map<String, List<String>> exactMembers;

  /// Items compared for near copies (exact duplicates fold into their rep).
  final List<PhotoFeatures> reps;
}

_Plan _plan(List<PhotoFeatures> photos, Set<GroupKind> kinds) {
  final exactMembers = <String, List<String>>{};
  if (kinds.contains(GroupKind.exact)) {
    final bySha = <String, List<PhotoFeatures>>{};
    for (final p in photos) {
      if (p.sha != null) (bySha[p.sha!] ??= []).add(p);
    }
    for (final list in bySha.values) {
      if (list.length < 2) continue;
      list.sort((a, b) => a.created.compareTo(b.created));
      exactMembers[list.first.id] = [for (final p in list) p.id];
    }
  }
  final inExactNotRep = <String>{for (final m in exactMembers.values) ...m.skip(1)};
  final reps = kinds.contains(GroupKind.near)
      ? [for (final p in photos) if (p.emb != null && !inExactNotRep.contains(p.id)) p]
      : <PhotoFeatures>[];
  return _Plan(exactMembers, reps);
}

List<PhotoGroup> _finish(
  _Plan plan,
  List<PhotoFeatures> photos,
  Set<GroupKind> kinds,
  List<Int32List> pairChunks,
  void Function(double)? onProgress,
) {
  final byId = {for (final p in photos) p.id: p};
  final groups = <PhotoGroup>[];
  final used = <String>{};
  PhotoGroup make(GroupKind k, List<String> ids) =>
      PhotoGroup(kind: k, ids: ids, suggestedKeepId: suggestKeeper(k, [for (final i in ids) byId[i]!]));

  // Near copies: union the pairs.
  final reps = plan.reps;
  final uf = _UnionFind(reps.length);
  for (final pairs in pairChunks) {
    for (var k = 0; k + 1 < pairs.length; k += 2) {
      uf.union(pairs[k], pairs[k + 1]);
    }
  }
  final clusters = <int, List<String>>{};
  for (var i = 0; i < reps.length; i++) {
    (clusters[uf.find(i)] ??= []).add(reps[i].id);
  }
  final mergedReps = <String>{};
  for (final c in clusters.values) {
    if (c.length < 2) continue;
    final ids = <String>[];
    for (final id in c) {
      final members = plan.exactMembers[id];
      if (members != null) {
        ids.addAll(members);
        mergedReps.add(id);
      } else {
        ids.add(id);
      }
    }
    groups.add(make(GroupKind.near, ids));
    used.addAll(ids);
  }
  plan.exactMembers.forEach((rep, members) {
    if (!mergedReps.contains(rep)) {
      groups.add(make(GroupKind.exact, members));
      used.addAll(members);
    }
  });

  // Same scene: leader clustering in time order over what's left (photos only).
  if (kinds.contains(GroupKind.scene)) {
    final rest = [
      for (final p in photos)
        if (p.emb != null && !p.isVideo && !used.contains(p.id)) p
    ]..sort((a, b) => a.created.compareTo(b.created));
    final leaders = <Float32x4List>[];
    final members = <List<String>>[];
    for (var i = 0; i < rest.length; i++) {
      final v = simdView(rest[i].emb!);
      var best = -1;
      var bestCos = Thresholds.sceneCos;
      for (var g = 0; g < leaders.length; g++) {
        final c = dot4(v, leaders[g]);
        if (c >= bestCos) {
          bestCos = c;
          best = g;
        }
      }
      if (best >= 0) {
        members[best].add(rest[i].id);
      } else {
        leaders.add(v);
        members.add([rest[i].id]);
      }
      if (onProgress != null && i % 200 == 0) onProgress(0.8 + 0.2 * i / rest.length);
    }
    for (final m in members) {
      if (m.length >= 2) groups.add(make(GroupKind.scene, m));
    }
  }
  onProgress?.call(1);
  return groups;
}

/// Builds groups for the requested [kinds]. Each photo ends up in at most one
/// group. Groups always have two or more photos.
List<PhotoGroup> buildGroups(
  List<PhotoFeatures> photos,
  Set<GroupKind> kinds, {
  void Function(double)? onProgress,
}) {
  final plan = _plan(photos, kinds);
  final pairs = nearPairs(plan.reps, 0, plan.reps.length);
  onProgress?.call(0.8);
  return _finish(plan, photos, kinds, [pairs], onProgress);
}

/// Same result as [buildGroups], but the slow pairwise comparison is spread
/// over [workers] background isolates. [onProgress] gets 0..1.
Future<List<PhotoGroup>> buildGroupsParallel(
  List<PhotoFeatures> photos,
  Set<GroupKind> kinds, {
  int workers = 3,
  void Function(double)? onProgress,
}) async {
  final plan = _plan(photos, kinds);
  final reps = plan.reps;
  final chunks = <Int32List>[];
  if (reps.length > 1) {
    final ranges = balancedRows(reps.length, workers * 4);
    var next = 0;
    var finished = 0;
    Future<void> worker() async {
      while (next < ranges.length) {
        final (s, e) = ranges[next++];
        final pairs = await Isolate.run(() => nearPairs(reps, s, e));
        chunks.add(pairs);
        finished++;
        onProgress?.call(0.8 * (finished / ranges.length));
      }
    }

    await Future.wait([for (var w = 0; w < workers; w++) worker()]);
  }
  onProgress?.call(0.8);
  return _finish(plan, photos, kinds, chunks, onProgress);
}
