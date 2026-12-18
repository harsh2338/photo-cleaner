# Photo Cleaner

An Android and iPhone app that finds duplicate and similar photos **entirely on the phone** and lets you move the extras to the trash. It never removes anything on its own.

## Scan types (pick any mix)
1. **Exact copies:** the same file saved more than once (SHA-256).
2. **Near copies:** bursts, re-downloads, and resized or re-saved versions (visual fingerprint plus the on-device AI model).
3. **Same scene:** different shots of the same moment. This one is opt-in and needs careful review.

Videos are included by default (exact and near copies, matched only with videos of the same length). Results can be sorted by **most space to free**, **largest file**, **newest** or **most items**, and filtered to photos or videos.

## Privacy
- The AI model (DINOv2-Small, Apache 2.0, int8, 24 MB) ships inside the app and runs locally through ONNX Runtime.
- The Android build has **no INTERNET permission** (it is stripped in the manifest).
- On iPhone, photos stored only in iCloud are skipped, so nothing is ever downloaded.

## Safety nets
- Nothing is pre-marked; you mark each photo yourself, or use "Mark all except ★" per group.
- At least one photo in every group is always kept, and favourites are protected.
- A Review screen lists everything before anything happens, then the phone's own confirmation dialog appears.
- Photos go to the system trash (Android 11+) or Recently Deleted (iOS) and can be restored for 30 days. The only code path that removes photos is `lib/platform/safe_trash.dart`, and a test enforces this.
- Every photo is re-checked right before removal, and a history log is kept.

## Install on Android (11 or newer)
APKs are not stored in this repository; build them with the commands below. Use `app-arm64-v8a-release.apk` for almost every modern phone, or `app-release.apk` (universal) if unsure. Allow "Install unknown apps" for your file manager when asked.

## Build
```bash
flutter pub get
flutter test
flutter build apk --release --split-per-abi   # Android
flutter build ios --release                     # iOS, on a Mac with Xcode (iOS 16+)
```
The release APK is signed with the debug key. Set up your own signing key before publishing to Play Store.

Design: `docs/superpowers/specs/2026-12-18-photo-cleaner-design.md`.
Model preparation scripts: `tool/model/`. The prepared model (`assets/models/dinov2_small.onnx`, 24 MB) is committed directly, so a fresh clone builds without any download.
