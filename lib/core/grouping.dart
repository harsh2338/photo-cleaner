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

/// True when two photos count as near copies (spec, "Matching").
bool isNearCopy(PhotoFeatures a, PhotoFeatures b) {
  final ea = a.emb, eb = b.emb;
  if (ea == null || eb == null) return false;
  // Never match a photo with a video; videos must be about the same length.
  if (a.isVideo != b.isVideo) return false;
  if (a.isVideo && (a.durationSec - b.durationSec).abs() > Thresholds.videoMaxDurationDiffSec) {
    return false;
  }
  final c = cosine(ea, eb);
  if (c >= Thresholds.nearCosStrong) return true;
  if (c >= Thresholds.nearCosWithHash &&
      a.dhash != null &&
      b.dhash != null &&
      hamming(a.dhash!, b.dhash!) <= Thresholds.nearMaxHamming) {
    return true;
  }
  if (c >= Thresholds.nearCosTightHash &&
      a.dhash != null &&
      b.dhash != null &&
      hamming(a.dhash!, b.dhash!) <= Thresholds.nearTightHamming) {
    return true;
  }
  if (c >= Thresholds.nearCosBurst &&
      a.created.difference(b.created).abs() <= Thresholds.burstWindow) {
    return true;
  }
  return false;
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

/// Builds groups for the requested [kinds]. Each photo ends up in at most one
/// group. Groups always have two or more photos.
///
/// [onProgress] receives a fraction in 0..1 (called sparingly).
List<PhotoGroup> buildGroups(
  List<PhotoFeatures> photos,
  Set<GroupKind> kinds, {
  void Function(double)? onProgress,
}) {
  final byId = {for (final p in photos) p.id: p};
  final groups = <PhotoGroup>[];
  final used = <String>{};

  PhotoGroup make(GroupKind k, List<String> ids) =>
      PhotoGroup(kind: k, ids: ids, suggestedKeepId: suggestKeeper(k, [for (final i in ids) byId[i]!]));

  // 1. Exact copies: same SHA-256.
  final exactMembers = <String, List<String>>{}; // representative id -> members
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
  final inExactNotRep = <String>{
    for (final m in exactMembers.values) ...m.skip(1),
  };

  // 2. Near copies over representatives (exact duplicates fold into their rep).
  final nearGroupsByRep = <List<String>>[];
  if (kinds.contains(GroupKind.near)) {
    final reps = [
      for (final p in photos)
        if (p.emb != null && !inExactNotRep.contains(p.id)) p
    ];
    final uf = _UnionFind(reps.length);
    for (var i = 0; i < reps.length; i++) {
      for (var j = i + 1; j < reps.length; j++) {
        if (isNearCopy(reps[i], reps[j])) uf.union(i, j);
      }
      if (onProgress != null && i % 200 == 0) onProgress(0.5 * i / reps.length);
    }
    final clusters = <int, List<String>>{};
    for (var i = 0; i < reps.length; i++) {
      (clusters[uf.find(i)] ??= []).add(reps[i].id);
    }
    for (final c in clusters.values) {
      if (c.length >= 2) nearGroupsByRep.add(c);
    }
  }

  // Merge exact members into near groups that contain their representative.
  final mergedReps = <String>{};
  for (final c in nearGroupsByRep) {
    final ids = <String>[];
    for (final id in c) {
      final members = exactMembers[id];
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
  exactMembers.forEach((rep, members) {
    if (!mergedReps.contains(rep)) {
      groups.add(make(GroupKind.exact, members));
      used.addAll(members);
    }
  });

  // 3. Same scene: leader clustering in time order over what's left.
  if (kinds.contains(GroupKind.scene)) {
    // Videos are left out: "same scene" is for photos only.
    final rest = [
      for (final p in photos)
        if (p.emb != null && !p.isVideo && !used.contains(p.id)) p
    ]..sort((a, b) => a.created.compareTo(b.created));
    final leaders = <PhotoFeatures>[];
    final members = <List<String>>[];
    for (var i = 0; i < rest.length; i++) {
      final p = rest[i];
      var best = -1;
      var bestCos = Thresholds.sceneCos;
      for (var g = 0; g < leaders.length; g++) {
        final c = cosine(p.emb!, leaders[g].emb!);
        if (c >= bestCos) {
          bestCos = c;
          best = g;
        }
      }
      if (best >= 0) {
        members[best].add(p.id);
      } else {
        leaders.add(p);
        members.add([p.id]);
      }
      if (onProgress != null && i % 200 == 0) onProgress(0.5 + 0.5 * i / rest.length);
    }
    for (final m in members) {
      if (m.length >= 2) groups.add(make(GroupKind.scene, m));
    }
  }
  onProgress?.call(1);
  return groups;
}
