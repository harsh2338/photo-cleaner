import 'dart:convert';
import 'dart:io';

import 'models.dart';

/// Everything needed to show the last results again after the app restarts:
/// the groups, what the user marked, and how the list was set up. Stored only
/// in the app's private folder on the phone.
class SavedResults {
  SavedResults({
    required this.savedAt,
    required this.kinds,
    required this.includeVideos,
    required this.complete,
    required this.itemsScanned,
    required this.groups,
    required this.items,
    required this.marked,
    this.sort,
    this.filter,
  });

  final DateTime savedAt;
  final Set<GroupKind> kinds;
  final bool includeVideos;

  /// False when the scan was stopped before it covered the whole library.
  final bool complete;
  final int itemsScanned;
  final List<PhotoGroup> groups;

  /// Only the items that are in a group (no fingerprints or model output).
  final Map<String, PhotoFeatures> items;
  final Set<String> marked;
  final String? sort;
  final String? filter;

  static const _version = 1;

  Map<String, Object?> toJson() => {
        'version': _version,
        'savedAt': savedAt.toIso8601String(),
        'kinds': [for (final k in kinds) k.name],
        'includeVideos': includeVideos,
        'complete': complete,
        'itemsScanned': itemsScanned,
        'groups': [
          for (final g in groups) {'kind': g.kind.name, 'ids': g.ids, 'keep': g.suggestedKeepId}
        ],
        'items': {
          for (final f in items.values)
            f.id: {
              'w': f.width,
              'h': f.height,
              'size': f.fileSize,
              'created': f.created.millisecondsSinceEpoch,
              'fav': f.favorite,
              'video': f.isVideo,
              'dur': f.durationSec,
              'sharp': f.sharpness,
            }
        },
        'marked': marked.toList(),
        'sort': sort,
        'filter': filter,
      };

  static SavedResults? fromJson(Map<String, dynamic> j) {
    if (j['version'] != _version) return null;
    GroupKind kind(String n) => GroupKind.values.byName(n);
    final items = <String, PhotoFeatures>{};
    (j['items'] as Map<String, dynamic>).forEach((id, v) {
      final m = v as Map<String, dynamic>;
      items[id] = PhotoFeatures(
        id: id,
        width: m['w'] as int,
        height: m['h'] as int,
        fileSize: m['size'] as int,
        created: DateTime.fromMillisecondsSinceEpoch(m['created'] as int),
        favorite: m['fav'] as bool,
        isVideo: m['video'] as bool,
        durationSec: m['dur'] as int,
        sharpness: (m['sharp'] as num).toDouble(),
      );
    });
    return SavedResults(
      savedAt: DateTime.parse(j['savedAt'] as String),
      kinds: {for (final k in j['kinds'] as List) kind(k as String)},
      includeVideos: j['includeVideos'] as bool,
      complete: j['complete'] as bool,
      itemsScanned: j['itemsScanned'] as int,
      groups: [
        for (final g in j['groups'] as List)
          PhotoGroup(
            kind: kind((g as Map)['kind'] as String),
            ids: (g['ids'] as List).cast<String>(),
            suggestedKeepId: g['keep'] as String,
          )
      ],
      items: items,
      marked: (j['marked'] as List).cast<String>().toSet(),
      sort: j['sort'] as String?,
      filter: j['filter'] as String?,
    );
  }
}

class ResultsStore {
  ResultsStore(this.file);
  final File file;

  Future<SavedResults?> load() async {
    try {
      if (!await file.exists()) return null;
      return SavedResults.fromJson(jsonDecode(await file.readAsString()) as Map<String, dynamic>);
    } catch (_) {
      return null; // Damaged or old format: just scan again.
    }
  }

  Future<void> save(SavedResults r) async {
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(r.toJson()), flush: true);
    await tmp.rename(file.path);
  }

  Future<void> clear() async {
    if (await file.exists()) await file.delete();
  }
}

/// Re-checks saved results against the library as it is now: drops items that
/// were deleted elsewhere, refreshes favourites, drops groups left with fewer
/// than two items, and fixes marks so no group is fully marked and no
/// favourite or vanished item stays marked.
class RestoredResults {
  RestoredResults(this.groups, this.items, this.marked, this.missing);
  final List<PhotoGroup> groups;
  final Map<String, PhotoFeatures> items;
  final Set<String> marked;
  final int missing;
}

RestoredResults reconcile(SavedResults saved, Map<String, bool?> favouriteNow) {
  // favouriteNow[id] == null means the item no longer exists.
  bool exists(String id) => favouriteNow[id] != null;
  final items = <String, PhotoFeatures>{};
  saved.items.forEach((id, f) {
    if (!exists(id)) return;
    items[id] = PhotoFeatures(
      id: id,
      width: f.width,
      height: f.height,
      fileSize: f.fileSize,
      created: f.created,
      favorite: favouriteNow[id]!,
      isVideo: f.isVideo,
      durationSec: f.durationSec,
      sharpness: f.sharpness,
    );
  });
  final groups = <PhotoGroup>[];
  for (final g in saved.groups) {
    final ids = [for (final id in g.ids) if (items.containsKey(id)) id];
    if (ids.length < 2) continue;
    groups.add(PhotoGroup(kind: g.kind, ids: ids, suggestedKeepId: ids.contains(g.suggestedKeepId) ? g.suggestedKeepId : ids.first));
  }
  final grouped = {for (final g in groups) ...g.ids};
  final marked = {
    for (final id in saved.marked)
      if (grouped.contains(id) && !(items[id]?.favorite ?? true)) id
  };
  for (final g in groups) {
    if (g.ids.every(marked.contains)) marked.remove(g.suggestedKeepId);
  }
  final missing = saved.items.keys.where((id) => !exists(id)).length;
  return RestoredResults(groups, items, marked, missing);
}
