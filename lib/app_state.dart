import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';

import 'core/feature_cache.dart';
import 'core/grouping.dart';
import 'core/history.dart';
import 'core/models.dart';
import 'core/selection.dart';
import 'core/sorting.dart';
import 'core/thumbnail_analysis.dart';
import 'core/trash_logic.dart';
import 'platform/embedder.dart';
import 'platform/library.dart';
import 'platform/safe_trash.dart';

class CancelledException implements Exception {}

// Top-level helpers so background isolates capture nothing from AppState.
List<ThumbAnalysis?> _analyzeBatch((List<Uint8List>, bool) m) => [
      for (final b in m.$1) b.isEmpty ? null : analyzeThumbnail(b, wantTensor: m.$2),
    ];

/// Streams the file so large videos never have to fit in memory.
Future<String> _sha256File(String path) async =>
    (await sha256.bind(File(path).openRead()).first).toString();

List<PhotoGroup> _groupAll((List<PhotoFeatures>, Set<GroupKind>) m) => buildGroups(m.$1, m.$2);

/// Outcome of one "Move to trash" request, shown to the user afterwards.
class TrashReport {
  TrashReport({required this.moved, required this.notMoved, required this.dropped, required this.bytes});
  final int moved;
  final int notMoved;
  final Map<String, String> dropped;
  final int bytes;
}

class AppState extends ChangeNotifier {
  AppState({PhotoLibrary? library, Embedder? embedder})
      : library = library ?? PhotoLibrary(),
        embedder = embedder ?? Embedder();

  final PhotoLibrary library;
  final Embedder embedder;
  final Selection selection = Selection();
  late FeatureCache _cache;
  late HistoryLog history;
  late File _dismissedFile;
  SafeTrash? _safeTrash;

  bool ready = false;
  PermissionState? permission;

  /// Scan types the user ticked on the home screen.
  final Set<GroupKind> chosenKinds = {GroupKind.exact, GroupKind.near};

  /// Whether videos are scanned too (exact and near copies only).
  bool includeVideos = true;

  // Scan progress.
  bool scanning = false;
  bool _cancel = false;
  String stage = '';
  int done = 0;
  int total = 0;

  // Results.
  Set<GroupKind> scannedKinds = {};
  List<PhotoGroup> groups = [];
  final Map<String, PhotoFeatures> features = {};
  final Map<String, AssetEntity> assets = {};
  int skippedNotOnDevice = 0;
  int photosScanned = 0;
  bool hasResults = false;

  final Map<String, Uint8List> _thumbs = {};

  Future<void> init() async {
    final dir = await getApplicationSupportDirectory();
    _cache = FeatureCache(File('${dir.path}/features.bin'));
    history = HistoryLog(File('${dir.path}/history.json'));
    _dismissedFile = File('${dir.path}/kept_groups.json');
    await history.load();
    if (await _dismissedFile.exists()) {
      try {
        selection.dismissedGroups.addAll((jsonDecode(await _dismissedFile.readAsString()) as List).cast<String>());
      } catch (_) {}
    }
    permission = await PhotoManager.getPermissionState(
      requestOption: const PermissionRequestOption(
        androidPermission: AndroidPermission(type: RequestType.common, mediaLocation: false),
      ),
    );
    ready = true;
    notifyListeners();
  }

  Future<void> requestPermission() async {
    permission = await library.requestPermission();
    notifyListeners();
  }

  void toggleKind(GroupKind k) {
    chosenKinds.contains(k) ? chosenKinds.remove(k) : chosenKinds.add(k);
    notifyListeners();
  }

  void setIncludeVideos(bool v) {
    includeVideos = v;
    notifyListeners();
  }

  void cancelScan() => _cancel = true;

  void _progress(String s, int d, int t) {
    stage = s;
    done = d;
    total = t;
    notifyListeners();
  }

  void _checkCancel() {
    if (_cancel) throw CancelledException();
  }

  /// Runs the chosen scans entirely on the phone. Returns false if cancelled.
  Future<bool> scan() async {
    if (scanning) return false;
    final kinds = {...chosenKinds};
    final wantEmb = kinds.contains(GroupKind.near) || kinds.contains(GroupKind.scene);
    scanning = true;
    _cancel = false;
    try {
      _progress('Reading your library…', 0, 0);
      await _cache.load();
      final all = await library.allMedia(includeVideos: includeVideos);
      _checkCancel();

      final local = <AssetEntity>[];
      var skipped = 0;
      for (var i = 0; i < all.length; i++) {
        if (await library.isOnDevice(all[i])) {
          local.add(all[i]);
        } else {
          skipped++;
        }
        if (i % 200 == 0) {
          _progress('Checking which photos are on this phone…', i, all.length);
          _checkCancel();
        }
      }

      if (wantEmb) {
        _progress('Loading the on-device model…', 0, local.length);
        await embedder.load();
      }

      // Analyse thumbnails (cached by modification time).
      final feats = <String, PhotoFeatures>{};
      final todo = <AssetEntity>[];
      for (final e in local) {
        final c = _cache.entries[e.id];
        final mod = e.modifiedDateSecond ?? 0;
        if (c != null && c.modified == mod && c.dhash != null && (!wantEmb || c.emb != null)) {
          feats[e.id] = _toFeatures(e, c);
        } else {
          todo.add(e);
        }
      }
      var analysed = local.length - todo.length;
      const batch = 8;
      for (var i = 0; i < todo.length; i += batch) {
        _checkCancel();
        final chunk = todo.sublist(i, (i + batch).clamp(0, todo.length));
        final thumbs = await Future.wait(chunk.map((e) => library.thumbnail(e)));
        final inputs = [for (final t in thumbs) t ?? Uint8List(0)];
        final results = await compute(_analyzeBatch, (inputs, wantEmb));
        final tensors = <Float32List>[];
        final tensorOwners = <int>[];
        for (var k = 0; k < chunk.length; k++) {
          final r = results[k];
          if (r?.tensor != null) {
            tensors.add(r!.tensor!);
            tensorOwners.add(k);
          }
        }
        final embs = wantEmb ? await embedder.embedBatch(tensors) : const <Float32List>[];
        final embFor = <int, Float32List>{for (var j = 0; j < tensorOwners.length; j++) tensorOwners[j]: embs[j]};
        for (var k = 0; k < chunk.length; k++) {
          final e = chunk[k];
          final r = results[k];
          if (r == null) continue;
          final old = _cache.entries[e.id];
          final c = CachedFeatures(
            modified: e.modifiedDateSecond ?? 0,
            dhash: r.dhash,
            sharpness: r.sharpness,
            emb: embFor[k] ?? (old?.modified == e.modifiedDateSecond ? old?.emb : null),
            sha: old?.modified == e.modifiedDateSecond ? old?.sha : null,
          );
          _cache.entries[e.id] = c;
          feats[e.id] = _toFeatures(e, c);
        }
        analysed += chunk.length;
        _progress(wantEmb ? 'Analysing photos with the on-device model…' : 'Fingerprinting photos…', analysed,
            local.length);
      }

      // Exact copies: only hash originals that could be identical
      // (same dimensions and same visual fingerprint).
      if (kinds.contains(GroupKind.exact)) {
        final buckets = <String, List<PhotoFeatures>>{};
        for (final f in feats.values) {
          (buckets['${f.isVideo}:${f.width}x${f.height}:${f.durationSec}:${f.dhash}'] ??= []).add(f);
        }
        final cands = [for (final b in buckets.values) if (b.length > 1) ...b];
        for (var i = 0; i < cands.length; i++) {
          _checkCancel();
          final f = cands[i];
          if (f.sha == null) {
            final file = await library.originalFile(assets[f.id]!);
            if (file != null) {
              f.sha = await compute(_sha256File, file.path);
              _cache.entries[f.id]?.sha = f.sha;
            }
          }
          _progress('Checking for exact copies…', i + 1, cands.length);
        }
      }
      await _cache.save();

      _progress('Grouping similar items…', 0, 0);
      final list = feats.values.toList();
      var found = await compute(_groupAll, (list, kinds));
      _checkCancel();

      // File sizes for photos in groups (for the "space freed" estimate).
      final grouped = {for (final g in found) ...g.ids};
      var n = 0;
      for (final id in grouped) {
        final f = feats[id]!;
        final size = await library.fileSize(assets[id]!);
        feats[id] = f.withFileSize(size);
        if (++n % 50 == 0) _progress('Measuring file sizes…', n, grouped.length);
      }
      found = [
        for (final g in found)
          PhotoGroup(kind: g.kind, ids: g.ids, suggestedKeepId: suggestKeeper(g.kind, [for (final i in g.ids) feats[i]!])),
      ];

      features
        ..clear()
        ..addAll(feats);
      groups = found;
      scannedKinds = kinds;
      skippedNotOnDevice = skipped;
      photosScanned = local.length;
      hasResults = true;
      // Keep earlier marks only for photos that are still in a group.
      selection.forgetMoved(selection.marked.where((id) => !grouped.contains(id)).toList());
      // Groups can change between scans: never leave a whole group marked.
      for (final g in groups) {
        if (g.ids.every(selection.isMarked)) selection.unmark(g.suggestedKeepId);
      }
      return true;
    } on CancelledException {
      return false;
    } finally {
      scanning = false;
      notifyListeners();
    }
  }

  PhotoFeatures _toFeatures(AssetEntity e, CachedFeatures c) {
    assets[e.id] = e;
    return PhotoFeatures(
      id: e.id,
      width: e.width,
      height: e.height,
      fileSize: 0,
      created: e.createDateTime,
      favorite: e.isFavorite,
      dhash: c.dhash,
      emb: c.emb,
      sha: c.sha,
      sharpness: c.sharpness,
      isVideo: e.type == AssetType.video,
      durationSec: e.duration,
    );
  }

  // ---------- Review ----------

  SortMode sortMode = SortMode.mostSpace;
  MediaFilter mediaFilter = MediaFilter.all;

  void setSort(SortMode m) {
    sortMode = m;
    notifyListeners();
  }

  void setFilter(MediaFilter m) {
    mediaFilter = m;
    notifyListeners();
  }

  bool get hasVideoGroups => groups.any((g) => groupIsVideo(g, features));

  /// Groups for one tab, sorted and filtered. Changing the sort or filter never
  /// changes what is marked.
  List<PhotoGroup> visibleGroups(GroupKind k) => sortAndFilter(
        [for (final g in groups) if (g.kind == k && !selection.dismissedGroups.contains(g.key)) g],
        features,
        sortMode,
        filter: mediaFilter,
      );

  List<String> orderedGroupIds(PhotoGroup g) => orderedIds(g, features, sortMode);

  int groupReclaimable(PhotoGroup g) => reclaimableBytes(g, features);

  int keptGroupCount(GroupKind k) =>
      groups.where((g) => g.kind == k && selection.dismissedGroups.contains(g.key)).length;

  MarkResult toggleMark(PhotoGroup g, String id) {
    final r = selection.toggle(g, id, features);
    notifyListeners();
    return r;
  }

  int markAllButSuggested(PhotoGroup g) {
    final n = selection.markAllButSuggested(g, features);
    notifyListeners();
    return n;
  }

  void clearGroup(PhotoGroup g) {
    selection.clear(g);
    notifyListeners();
  }

  Future<void> keepAll(PhotoGroup g) async {
    selection.keepAll(g);
    notifyListeners();
    await _saveDismissed();
  }

  Future<void> showKeptAgain(GroupKind k) async {
    for (final g in groups.where((g) => g.kind == k)) {
      selection.restoreGroup(g);
    }
    notifyListeners();
    await _saveDismissed();
  }

  Future<void> _saveDismissed() =>
      _dismissedFile.writeAsString(jsonEncode(selection.dismissedGroups.toList()), flush: true);

  void unmark(String id) {
    selection.unmark(id);
    notifyListeners();
  }

  int get markedBytes => selection.markedBytes(features);

  PhotoGroup? groupOf(String id) {
    for (final g in groups) {
      if (g.ids.contains(id)) return g;
    }
    return null;
  }

  Future<Uint8List?> thumb(String id, {int size = 320}) async {
    final key = '$id@$size';
    final hit = _thumbs[key];
    if (hit != null) return hit;
    final e = assets[id];
    if (e == null) return null;
    final b = await library.thumbnail(e, size: size);
    if (b != null) {
      if (_thumbs.length > 400) _thumbs.remove(_thumbs.keys.first);
      _thumbs[key] = b;
    }
    return b;
  }

  /// Sends the user's marked photos to the system trash. Called only from the
  /// Review screen's button; the OS then asks the user to confirm again.
  Future<TrashReport> moveMarkedToTrash() async {
    final marked = selection.marked;
    final live = <String, LiveState>{};
    final ids = {...marked, for (final id in marked) ...?groupOf(id)?.ids};
    for (final id in ids) {
      final e = await AssetEntity.fromId(id);
      live[id] = LiveState(exists: e != null, favorite: e?.isFavorite ?? false);
    }
    final check = revalidate(marked, groups, live);
    for (final id in check.dropped.keys) {
      selection.unmark(id);
    }
    _safeTrash ??= await createSafeTrash();
    final result = await _safeTrash!.moveToTrash(check.ok);
    final bytes = result.moved.fold<int>(0, (s, id) => s + (features[id]?.fileSize ?? 0));
    if (result.moved.isNotEmpty) {
      await history.add(HistoryEntry(
          time: DateTime.now(), ids: result.moved.toList(), bytes: bytes, notMoved: result.notMoved.length));
    }
    _removeFromResults(result.moved);
    notifyListeners();
    return TrashReport(
        moved: result.moved.length, notMoved: result.notMoved.length, dropped: check.dropped, bytes: bytes);
  }

  void _removeFromResults(Set<String> moved) {
    if (moved.isEmpty) return;
    selection.forgetMoved(moved);
    groups = [
      for (final g in groups)
        if (g.ids.where((id) => !moved.contains(id)).length >= 2)
          PhotoGroup(
            kind: g.kind,
            ids: g.ids.where((id) => !moved.contains(id)).toList(),
            suggestedKeepId: moved.contains(g.suggestedKeepId)
                ? g.ids.firstWhere((id) => !moved.contains(id))
                : g.suggestedKeepId,
          ),
    ];
    for (final id in moved) {
      features.remove(id);
      assets.remove(id);
      _cache.entries.remove(id);
    }
    _cache.save();
  }
}
