# Photo Cleaner Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans (Harsh asked for no waiting; native execution). Steps use checkbox (`- [ ]`) syntax.

**Goal:** Flutter app (Android APK first, iOS from same code) that finds exact copies, near copies and same-scene photos on-device and lets the user move chosen extras to the system trash.

**Architecture:** Pure-Dart core (`lib/core/`) for hashing, similarity, grouping, keeper choice and selection safety rules, fully unit-tested without plugins. Platform layer (`lib/platform/`) wraps photo_manager (library, thumbnails, SafeTrash) and flutter_onnxruntime (embedder). UI (`lib/ui/`) uses plain StatefulWidgets plus a single `ChangeNotifier` app state.

**Tech Stack:** Flutter 3.50.3, photo_manager ^3.12.0, flutter_onnxruntime ^1.10.0, image ^4.13.1, crypto ^3.0.8, path_provider, wakelock_plus. Model: DINOv2-Small ONNX (quantised), `assets/models/dinov2_small_q.onnx`.

**Spec:** `docs/superpowers/specs/2026-12-18-photo-cleaner-design.md`

## Global Constraints

- Android minSdk 30; iOS deployment target 16.0.
- No `android.permission.INTERNET` in release manifest (`tools:node="remove"`).
- Only `SafeTrash` may call `PhotoManager.editor`; Android path calls only `moveToTrash`.
- Skip any iOS asset where `isLocallyAvailable(isOrigin: true)` is false.
- Thresholds live only in `lib/core/thresholds.dart`: near `cos≥0.95` | (`cos≥0.90` & `ham≤10`) | (`cos≥0.88` & Δt≤10s); scene leader `cos≥0.80`.
- Removal mark and suggested-keeper badge use different icons and colours; marks never pre-set.

## Review Focus

1. Library with 0 or 1 photos → "No duplicates found", no crash. (Task 3 test `groupsEmptyLibrary`)
2. User denies photo permission or grants limited access → explanatory screen, not a blank list. (Task 6 manual check + `PermissionGate` widget test)
3. User cancels the OS trash dialog → nothing marked as moved, marks kept. (Task 5 test `trashDeclinedKeepsMarks`)
4. Photo deleted outside the app between scan and removal → dropped at re-validation with a note. (Task 5 test `revalidateDropsMissing`)
5. A photo appearing in two scan types → appears in only one group. (Task 3 test `photoInOneGroupOnly`)

---

### Task 1: Project scaffold, model asset, manifest hardening
**Files:** `pubspec.yaml`, `android/app/src/main/AndroidManifest.xml`, `android/app/build.gradle*`, `android/app/proguard-rules.pro`, `ios/Runner/Info.plist`, `assets/models/`
- [ ] `flutter create --org com.harsh --platforms android,ios photo_cleaner`; add deps.
- [ ] Manifest: READ_MEDIA_IMAGES, READ_EXTERNAL_STORAGE (maxSdk 32), ACCESS_MEDIA_LOCATION; INTERNET removed via tools; minSdk 30.
- [ ] Info.plist NSPhotoLibraryUsageDescription; PHPhotoLibraryPreventAutomaticLimitedAccessAlert.
- [ ] Verify: `flutter build apk --debug` succeeds.

### Task 2: Core math (`lib/core/hashing.dart`, `similarity.dart`, `thresholds.dart`)
**Produces:** `int dHash(Uint8List gray9x8)`, `int hamming(int a, int b)`, `double cosine(Float32List a, Float32List b)` (inputs pre-normalised → dot), `double laplacianVariance(Uint8List gray, int w, int h)`, `Float32List l2normalize(Float32List)`.
- [ ] Tests: identical → ham 0; inverted gradient → ham 64; cosine(v,v)=1; orthogonal=0; flat image sharpness 0 < checkerboard sharpness.
- [ ] Implement; `flutter test test/core`.

### Task 3: Grouping (`lib/core/grouping.dart`, `models.dart`)
**Produces:** `class PhotoFeatures {String id; int width,height,fileSize; DateTime created; bool favorite; int? dhash; Float32List? emb; String? sha; double sharpness;}`, `enum GroupKind {exact, near, scene}`, `class PhotoGroup {GroupKind kind; List<String> ids; String suggestedKeepId;}`, `List<PhotoGroup> buildGroups(List<PhotoFeatures> photos, Set<GroupKind> kinds)`.
- [ ] Tests: `groupsEmptyLibrary`; exact groups by sha; burst within 10s at cos 0.89 → near; cos 0.85 → scene not near; leader clustering doesn't chain (A~B, B~C, A≁C → C not with A); `photoInOneGroupOnly`; keeper = highest pixels×(1+sharp), exact → oldest.
- [ ] Implement union-find + leader clustering per spec.

### Task 4: Selection safety (`lib/core/selection.dart`)
**Produces:** `class Selection` with `bool canMark(PhotoGroup g, String id, Map<String,PhotoFeatures> f)`, `MarkResult toggle(...)` (`ok | lastInGroup | favorite`), `markAllButSuggested(g)`, `keepAll(g)` (dismissed set), `clear(g)`, `Set<String> marked`, `int markedBytes`.
- [ ] Tests: can't mark last unmarked; can't mark favourite; markAllButSuggested skips favourites & keeper; nothing marked initially.

### Task 5: Platform services (`lib/platform/library.dart`, `embedder.dart`, `safe_trash.dart`, `cache.dart`, `history.dart`)
**Produces:** `Library.loadAssets()`, `Library.thumb(id, 256)`, `Embedder.load()`/`embed(Uint8List jpeg) → Float32List`, `SafeTrash.moveToTrash(List<AssetEntity>) → TrashResult{moved, notMoved}`, `SafeTrash.revalidate(...)`, `FeatureCache`, `HistoryLog`.
- [ ] Preprocess: decode thumbnail, resize short side 256, centre-crop 224, ImageNet mean/std, NCHW float32.
- [ ] SafeTrash: Android API<30 → throw; Android uses editor.android.moveToTrash; iOS uses editor.deleteWithIds; returned ids = moved.
- [ ] Tests (pure parts behind interfaces): `trashDeclinedKeepsMarks`, `revalidateDropsMissing`, preprocessing shape/normalisation; grep test: only safe_trash.dart references `PhotoManager.editor`.

### Task 6: Scan orchestration + UI (`lib/app_state.dart`, `lib/ui/*`)
- [ ] Home (3 cards, Scan), PermissionGate, Scanning (progress, cancel, wakelock), Results (tabs, bottom bar), GroupCard, Viewer (PageView + InteractiveViewer + mark toggle), Review, Result, History/Help.
- [ ] Widget test: home renders 3 options, Scan disabled with none ticked.

### Task 7: Model check, thresholds, release APK
- [ ] Python onnxruntime on synthetic pairs; record numbers in spec; adjust thresholds.
- [ ] `flutter analyze` clean, `flutter test` pass, `flutter build apk --release`; `aapt dump permissions` shows no INTERNET.
- [ ] Copy APK + source to `/mnt/project-files/photo-cleaner/`.
