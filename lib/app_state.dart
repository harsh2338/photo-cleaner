import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:scan_keepalive/scan_keepalive.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'core/feature_cache.dart';
import 'core/grouping.dart';
import 'core/history.dart';
import 'core/refresh_policy.dart';
import 'core/results_store.dart';
import 'core/models.dart';
import 'core/selection.dart';
import 'core/sorting.dart';
import 'core/thumbnail_analysis.dart';
import 'core/trash_logic.dart';
import 'platform/embedder.dart';
import 'platform/library.dart';
import 'platform/safe_trash.dart';

class CancelledException implements Exception {}

class _Prepared {
  _Prepared(this.items, this.cached, this.results, this.skipped);
  final List<AssetEntity> items;
  final List<CachedFeatures?> cached;
  final List<ThumbAnalysis?> results;
  final int skipped;
}

List<ThumbAnalysis?> _analyzeBatch((List<Uint8List>, bool) m) => [
      for (final b in m.$1) b.isEmpty ? null : analyzeThumbnail(b, wantTensor: m.$2),
    ];

Future<String> _sha256File(String path) async =>
    (await sha256.bind(File(path).openRead()).first).toString();

Future<void> _groupEntry((SendPort, List<PhotoFeatures>, Set<GroupKind>, int) m) async {
  final (port, list, kinds, workers) = m;
  var last = -1;
  final groups = await buildGroupsParallel(list, kinds, workers: workers, onProgress: (p) {
    final pct = (p * 100).floor();
    if (pct != last) {
      last = pct;
      port.send(pct);
    }
  });
  port.send(groups);
}

Future<List<PhotoGroup>> _groupWithProgress(
    List<PhotoFeatures> list, Set<GroupKind> kinds, void Function(int pct)? onPercent) async {
  final port = ReceivePort();
  final workers = (Platform.numberOfProcessors - 1).clamp(1, 6);
  final done = Completer<List<PhotoGroup>>();
  port.listen((msg) {
    if (msg is int) {
      onPercent?.call(msg);
    } else if (msg is List<PhotoGroup>) {
      done.complete(msg);
      port.close();
    } else if (msg is List && !done.isCompleted) {
      done.completeError(StateError('Grouping failed: ${msg.first}'));
      port.close();
    }
  });
  try {
    await Isolate.spawn(_groupEntry, (port.sendPort, list, kinds, workers), errorsAreFatal: true,
        onError: port.sendPort);
  } catch (e) {
    port.close();
    rethrow;
  }
  return done.future;
}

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

  final Set<GroupKind> chosenKinds = {GroupKind.exact, GroupKind.near};

  bool includeVideos = true;

  bool scanning = false;
  bool _cancel = false;
  String stage = '';
  int done = 0;
  int total = 0;

  Set<GroupKind> scannedKinds = {};
  List<PhotoGroup> groups = [];
  final Map<String, PhotoFeatures> features = {};
  final Map<String, AssetEntity> assets = {};
  int skippedNotOnDevice = 0;
  int photosScanned = 0;
  bool hasResults = false;

  final Map<String, Uint8List> _thumbs = {};

  Future<void> init() async {
    await initStorage(await getApplicationSupportDirectory());
    permission = await PhotoManager.getPermissionState(
      requestOption: const PermissionRequestOption(
        androidPermission: AndroidPermission(type: RequestType.common, mediaLocation: false),
      ),
    );
    _lifecycle = AppLifecycleListener(onPause: persistNow, onDetach: persistNow);
    if (permission?.hasAccess ?? false) {
      if (await restoreResults()) {
        startScan(quiet: true);
      } else {
        await _cache.load();
        if (_cache.entries.isNotEmpty) startScan(quiet: true);
      }
    }
    ready = true;
    notifyListeners();
  }

  AppLifecycleListener? _lifecycle;

  @override
  void dispose() {
    _lifecycle?.dispose();
    _persistTimer?.cancel();
    super.dispose();
  }

  Future<void> initStorage(Directory dir) async {
    _results = ResultsStore(File('${dir.path}/results.json'));
    _storageReady = true;
    _cache = FeatureCache(File('${dir.path}/features.bin'));
    history = HistoryLog(File('${dir.path}/history.json'));
    _dismissedFile = File('${dir.path}/kept_groups.json');
    await history.load();
    if (await _dismissedFile.exists()) {
      try {
        selection.dismissedGroups.addAll((jsonDecode(await _dismissedFile.readAsString()) as List).cast<String>());
      } catch (_) {}
    }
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

  late ResultsStore _results;
  bool _storageReady = false;
  Timer? _persistTimer;

  DateTime? restoredFrom;

  Future<AssetEntity?> Function(String id) assetLookup = AssetEntity.fromId;

  bool _scanIncludedVideos = true;

  void _changed() {
    notifyListeners();
    _schedulePersist();
  }

  void _schedulePersist() {
    if (!_storageReady) return;
    _persistTimer?.cancel();
    _persistTimer = Timer(const Duration(milliseconds: 600), persistNow);
  }

  Future<void> persistNow() async {
    _persistTimer?.cancel();
    if (!hasResults || !_storageReady) return;
    final ids = {for (final g in groups) ...g.ids};
    try {
      await _results.save(SavedResults(
        savedAt: DateTime.now(),
        kinds: scannedKinds,
        includeVideos: _scanIncludedVideos,
        complete: scanFinished,
        itemsScanned: photosScanned,
        groups: groups,
        items: {for (final id in ids) if (features[id] != null) id: features[id]!},
        marked: selection.marked,
        sort: sortMode.name,
        filter: mediaFilter.name,
      ));
    } catch (_) {
    }
  }

  Future<bool> restoreResults() async {
    final saved = await _results.load();
    if (saved == null) return false;
    final favNow = <String, bool?>{};
    for (final id in saved.items.keys) {
      final e = await assetLookup(id);
      favNow[id] = e?.isFavorite;
      if (e != null) assets[id] = e;
    }
    final r = reconcile(saved, favNow);
    features
      ..clear()
      ..addAll(r.items);
    groups = r.groups;
    selection.restore(r.marked);
    scannedKinds = saved.kinds;
    _scanIncludedVideos = saved.includeVideos;
    photosScanned = saved.itemsScanned;
    scanFinished = saved.complete;
    sortMode = SortMode.values.asNameMap()[saved.sort] ?? SortMode.mostSpace;
    mediaFilter = MediaFilter.values.asNameMap()[saved.filter] ?? MediaFilter.all;
    restoredFrom = saved.savedAt;
    hasResults = true;
    if (r.missing > 0) _schedulePersist();
    notifyListeners();
    return true;
  }

  bool progressIsPercent = false;

  String get progressText => total <= 0 ? '' : (progressIsPercent ? '$done%' : '$done of $total');

  void _progress(String s, int d, int t, {bool percent = false}) {
    final stageChanged = s != stage;
    stage = s;
    done = d;
    total = t;
    progressIsPercent = percent;
    notifyListeners();
    final now = DateTime.now();
    if (scanning && !quietScan && (stageChanged || now.difference(_lastNotice) > const Duration(seconds: 1))) {
      _lastNotice = now;
      ScanKeepAlive.update(
        title: 'Scanning photos${t > 0 ? ': $progressText' : ''}',
        text: groups.isEmpty ? s : '${groups.length} groups found so far · everything stays on this phone',
        done: d,
        total: t,
      );
    }
  }

  void _checkCancel() {
    if (_cancel) throw CancelledException();
  }

  void startScan({bool quiet = false}) {
    if (scanning) return;
    scanError = null;
    if (!quiet) scanFinished = false;
    scan(quiet: quiet).catchError((Object e) {
      scanError = '$e';
      notifyListeners();
      return false;
    });
  }

  String? scanError;
  bool scanFinished = false;

  final Set<String> _removedDuringScan = {};

  final RefreshPolicy _refreshPolicy = RefreshPolicy();
  Future<void>? _regrouping;
  Future<void> _cacheSaves = Future.value();

  Future<void> _saveCache() => _cacheSaves = _cacheSaves.then((_) => _cache.save()).catchError((_) {});

  bool quietScan = false;

  bool progressiveScan = false;

  DateTime _lastNotice = DateTime(0);

  Future<bool> scan({bool quiet = false}) async {
    if (scanning) return false;
    final kinds = (quiet && scannedKinds.isNotEmpty) ? {...scannedKinds} : {...chosenKinds};
    final videos = (quiet && scannedKinds.isNotEmpty) ? _scanIncludedVideos : includeVideos;
    final keepVisible = groups.isNotEmpty;
    progressiveScan = !keepVisible;
    quietScan = quiet;
    final wantEmb = kinds.contains(GroupKind.near) || kinds.contains(GroupKind.scene);
    scanning = true;
    _cancel = false;
    _removedDuringScan.clear();
    _refreshPolicy.reset();
    final feats = <String, PhotoFeatures>{};
    final sizes = <String, int>{
      for (final f in features.values)
        if (f.fileSize > 0) f.id: f.fileSize
    };
    try {
      await _wakelock(true);
      if (!quiet) {
        await ScanKeepAlive.start(
          title: 'Scanning photos',
          text: 'Everything stays on this phone',
          onStopRequested: cancelScan,
        );
      }
      _progress('Reading your library…', 0, 0);
      await _cache.load();
      final all = await library.allMedia(includeVideos: videos);
      _checkCancel();
      if (wantEmb) {
        _progress('Loading the on-device model…', 0, all.length);
        await embedder.load();
      }
      if (!keepVisible) {
        groups = [];
        features.clear();
        scannedKinds = kinds;
        _scanIncludedVideos = videos;
        photosScanned = 0;
        skippedNotOnDevice = 0;
        hasResults = true;
        restoredFrom = null;
      }
      var skipped = 0;

      const batch = 8;
      Future<_Prepared>? next = _prepare(all, 0, batch, wantEmb);
      for (var i = 0; i < all.length; i += batch) {
        _checkCancel();
        final prepared = await next!;
        next = i + batch < all.length ? _prepare(all, i + batch, batch, wantEmb) : null;
        skipped += prepared.skipped;
        if (!keepVisible) skippedNotOnDevice = skipped;

        final tensors = <Float32List>[];
        final owners = <int>[];
        for (var k = 0; k < prepared.items.length; k++) {
          final t = prepared.results[k]?.tensor;
          if (t != null) {
            tensors.add(t);
            owners.add(k);
          }
        }
        final embs = tensors.isEmpty ? const <Float32List>[] : await embedder.embedBatch(tensors);
        final embFor = <int, Float32List>{for (var j = 0; j < owners.length; j++) owners[j]: embs[j]};
        for (var k = 0; k < prepared.items.length; k++) {
          final e = prepared.items[k];
          final cached = prepared.cached[k];
          if (cached != null) {
            feats[e.id] = _toFeatures(e, cached);
            continue;
          }
          final r = prepared.results[k];
          if (r == null) continue;
          final old = _cache.entries[e.id];
          final same = old?.modified == e.modifiedDateSecond;
          final c = CachedFeatures(
            modified: e.modifiedDateSecond ?? 0,
            dhash: r.dhash,
            sharpness: r.sharpness,
            emb: embFor[k] ?? (same ? old?.emb : null),
            sha: same ? old?.sha : null,
          );
          _cache.entries[e.id] = c;
          feats[e.id] = _toFeatures(e, c);
        }
        if (!keepVisible) photosScanned = feats.length;
        final analysed = (i + batch).clamp(0, all.length);
        _progress(wantEmb ? 'Analysing with the on-device model…' : 'Fingerprinting…', analysed, all.length);

        if (!keepVisible && _regrouping == null && _refreshPolicy.shouldRefresh(feats.length)) {
          _refreshPolicy.refreshed(feats.length);
          final snapshot = Map<String, PhotoFeatures>.of(feats);
          _regrouping = _regroup(snapshot, sizes, kinds).whenComplete(() => _regrouping = null);
          _saveCache();
        }
        await Future<void>.delayed(Duration.zero);
      }
      await _regrouping;
      _checkCancel();
      _progress('Grouping similar items…', 0, 100, percent: true);
      await _regroup(feats, sizes, kinds, showProgress: true);
      await _saveCache();
      skippedNotOnDevice = skipped;
      photosScanned = feats.length;
      scannedKinds = kinds;
      restoredFrom = null;
      scanFinished = true;
      hasResults = true;
      await persistNow();
      return true;
    } on CancelledException {
      await _regrouping;
      await _saveCache();
      return false;
    } finally {
      scanning = false;
      quietScan = false;
      await _wakelock(false);
      await ScanKeepAlive.stop();
      _schedulePersist();
      notifyListeners();
    }
  }

  Future<void> _wakelock(bool on) async {
    try {
      on ? await WakelockPlus.enable() : await WakelockPlus.disable();
    } catch (_) {
    }
  }

  Future<_Prepared> _prepare(List<AssetEntity> all, int start, int count, bool wantEmb) async {
    final chunk = all.sublist(start, (start + count).clamp(0, all.length));
    final onDevice = await Future.wait(chunk.map(library.isOnDevice));
    final items = <AssetEntity>[
      for (var k = 0; k < chunk.length; k++)
        if (onDevice[k] && !_removedDuringScan.contains(chunk[k].id)) chunk[k]
    ];
    final skipped = onDevice.where((x) => !x).length;
    final cached = <CachedFeatures?>[];
    final need = <int>[];
    for (var k = 0; k < items.length; k++) {
      final e = items[k];
      final c = _cache.entries[e.id];
      final ok = c != null && c.modified == (e.modifiedDateSecond ?? 0) && c.dhash != null && (!wantEmb || c.emb != null);
      cached.add(ok ? c : null);
      if (!ok) need.add(k);
    }
    final thumbs = await Future.wait(need.map((k) => library.thumbnail(items[k])));
    final analysed = need.isEmpty
        ? const <ThumbAnalysis?>[]
        : await compute(_analyzeBatch, ([for (final t in thumbs) t ?? Uint8List(0)], wantEmb));
    final results = List<ThumbAnalysis?>.filled(items.length, null);
    for (var j = 0; j < need.length; j++) {
      results[need[j]] = analysed[j];
    }
    return _Prepared(items, cached, results, skipped);
  }

  Future<void> _regroup(Map<String, PhotoFeatures> feats, Map<String, int> sizes, Set<GroupKind> kinds,
      {bool showProgress = false}) async {
    if (kinds.contains(GroupKind.exact)) {
      final buckets = <String, List<PhotoFeatures>>{};
      for (final f in feats.values) {
        (buckets['${f.isVideo}:${f.width}x${f.height}:${f.durationSec}:${f.dhash}'] ??= []).add(f);
      }
      for (final b in buckets.values) {
        if (b.length < 2) continue;
        for (final f in b) {
          if (f.sha != null || _cancel) continue;
          final e = assets[f.id];
          final file = e == null ? null : await library.originalFile(e);
          if (file != null) {
            f.sha = await compute(_sha256File, file.path);
            _cache.entries[f.id]?.sha = f.sha;
          }
        }
      }
    }
    final list = [for (final f in feats.values) if (!_removedDuringScan.contains(f.id)) f];
    var found = await _groupWithProgress(list, kinds,
        showProgress ? (pct) => _progress('Grouping similar items…', (pct * 0.9).round(), 100, percent: true) : null);
    if (showProgress) _progress('Measuring file sizes…', 90, 100, percent: true);

    final byId = {for (final f in list) f.id: f};
    for (final g in found) {
      for (final id in g.ids) {
        if (!sizes.containsKey(id)) {
          final e = assets[id];
          sizes[id] = e == null ? 0 : await library.fileSize(e);
        }
      }
    }
    final sized = <String, PhotoFeatures>{
      for (final f in list) f.id: sizes.containsKey(f.id) ? f.withFileSize(sizes[f.id]!) : f,
    };
    found = [
      for (final g in found)
        if (g.ids.where((id) => !_removedDuringScan.contains(id)).length >= 2)
          PhotoGroup(
              kind: g.kind,
              ids: [for (final id in g.ids) if (!_removedDuringScan.contains(id)) id],
              suggestedKeepId: suggestKeeper(g.kind, [
                for (final id in g.ids)
                  if (!_removedDuringScan.contains(id)) sized[id] ?? byId[id]!
              ])),
    ];
    features
      ..clear()
      ..addAll(sized);
    groups = found;
    final grouped = {for (final g in found) ...g.ids};
    selection.forgetMoved(selection.marked.where((id) => !grouped.contains(id)).toList());
    selection.repairGroups(found);
    _changed();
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

  SortMode sortMode = SortMode.mostSpace;
  MediaFilter mediaFilter = MediaFilter.all;

  void setSort(SortMode m) {
    sortMode = m;
    _changed();
  }

  void setFilter(MediaFilter m) {
    mediaFilter = m;
    _changed();
  }

  bool get hasVideoGroups => groups.any((g) => groupIsVideo(g, features));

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
    _changed();
    return r;
  }

  int markAllButSuggested(PhotoGroup g) {
    final n = selection.markAllButSuggested(g, features);
    _changed();
    return n;
  }

  int markAllButSuggestedIn(List<PhotoGroup> list) {
    var n = 0;
    for (final g in list) {
      n += selection.markAllButSuggested(g, features);
    }
    _changed();
    return n;
  }

  (int, int) previewMarkAll(List<PhotoGroup> list) {
    var n = 0, bytes = 0;
    for (final g in list) {
      for (final id in g.ids) {
        if (id == g.suggestedKeepId || selection.isMarked(id) || (features[id]?.favorite ?? true)) continue;
        n++;
        bytes += features[id]?.fileSize ?? 0;
      }
    }
    return (n, bytes);
  }

  void clearMarksIn(List<PhotoGroup> list) {
    for (final g in list) {
      selection.clear(g);
    }
    _changed();
  }

  void clearGroup(PhotoGroup g) {
    selection.clear(g);
    _changed();
  }

  Future<void> keepAll(PhotoGroup g) async {
    selection.keepAll(g);
    _changed();
    await _saveDismissed();
  }

  Future<void> showKeptAgain(GroupKind k) async {
    for (final g in groups.where((g) => g.kind == k)) {
      selection.restoreGroup(g);
    }
    _changed();
    await _saveDismissed();
  }

  Future<void> _saveDismissed() =>
      _dismissedFile.writeAsString(jsonEncode(selection.dismissedGroups.toList()), flush: true);

  void unmark(String id) {
    selection.unmark(id);
    _changed();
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
    _changed();
    return TrashReport(
        moved: result.moved.length, notMoved: result.notMoved.length, dropped: check.dropped, bytes: bytes);
  }

  void _removeFromResults(Set<String> moved) {
    if (moved.isEmpty) return;
    _removedDuringScan.addAll(moved);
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
    _saveCache();
  }
}
