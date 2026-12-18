# Photo Cleaner: design

Date: 2026-12-18. Requested by Harsh. Status: approved in conversation (Harsh: "yes proceed with all the steps until the apk is ready").

## Intent

An Android and iOS app that finds duplicate and similar photos in the user's library so they can remove the extras and keep the unique ones. Harsh's hard rules:

1. Everything happens on the phone. No photo, fingerprint or result ever leaves the device.
2. The similarity model ships inside the app.
3. Several independent safety nets against removing a photo by mistake.
4. **The user makes the final call on every removal. The app never removes a photo on its own.**

## Goals

- Three scan types, chosen by the user on the home screen (any mix):
  1. **Exact copies:** byte-for-byte identical files.
  2. **Near copies:** bursts, re-downloads (e.g. WhatsApp), resaved/resized/recompressed copies, light edits.
  3. **Same scene:** different shots of the same scene or subject.
- Easy review: grouped results, a suggested photo to keep, full-screen compare, a clear count of what will be removed and how much space that frees.
- Produce an Android APK. The iOS project uses the same code but has to be built on a Mac with Xcode.

## Non-goals (v1)

- Videos, blurry/low-quality detection, screenshot cleanup, cloud backup, accounts, analytics, ads.
- Merging metadata between duplicates.

## Anti-goals (would be a failure even if it works)

- Any network traffic, including downloading iCloud originals.
- Any permanent delete call, or any removal the user didn't explicitly confirm.
- Photos ticked for removal without the user ticking them.

## Constraints

- **Android 11+ (minSdk 30):** that's where the system trash (`MediaStore.createTrashRequest`) exists. Below 30 the only delete is permanent, so those devices aren't supported.
- **iOS 16+** (ONNX Runtime minimum). Removal uses `PHAssetChangeRequest.deleteAssets`, which shows the system prompt and moves photos to Recently Deleted for 30 days.
- **No INTERNET permission** in the Android release manifest. It's removed with `tools:node="remove"`, so a plugin can't merge it back in.
- **iOS iCloud photos:** photo_manager allows network access when it loads iCloud images. So the app checks `isLocallyAvailable(isOrigin: true)` first and skips any photo that isn't fully on the device. The scan summary shows how many were skipped.

## Approaches considered

| Approach | Trade-off | Verdict |
|---|---|---|
| Flutter (Dart) | One codebase. Mature plugins: photo_manager for the library and trash, flutter_onnxruntime for the model. | **Chosen** (Claude's call, since Harsh left the how open) |
| Native Swift + Kotlin | Best performance, but every feature is written twice | Rejected |
| React Native | One codebase, but weaker on-device ML support | Rejected |

Model options: **DINOv2-Small** (Apache 2.0, about 22M parameters, 384-d embedding; built for image-to-image similarity) was chosen over MobileCLIP2 (faster, but under Apple's research-only licence) and CLIP ViT-B/32 (larger, and tuned to semantics rather than visual sameness).

## How it works

### Data pipeline (per photo, cached by asset id + modified time)

1. **Metadata:** id, dimensions, creation time, file size, favourite flag.
2. **Thumbnail:** 256 px JPEG via `thumbnailDataWithSize`. This is a local thumbnail, never the original.
3. **dHash:** 64-bit difference hash from a 9x8 greyscale image of the thumbnail.
4. **Embedding** (scan types 2 and 3 only): the thumbnail is resized and centre-cropped to 224x224, ImageNet-normalised and run through the quantised DINOv2-Small ONNX model. The output is an L2-normalised CLS vector (384 floats).
5. **Sharpness:** variance of the Laplacian on the greyscale thumbnail. Used to choose the suggested keeper.

The cache is a binary file in app support storage. A re-scan only processes new or changed photos.

### Matching

- **Exact:** bucket photos by (file size, width, height). Within a bucket of 2 or more, SHA-256 the original bytes, but only for photos that are on the device. Groups are photos with the same hash.
- **Near copies:** photos A and B match if `cos(A,B) ≥ 0.95`, or if `cos ≥ 0.90` and `hamming(dHash) ≤ 10`, or if `cos ≥ 0.80` and `hamming ≤ 4` (heavily recompressed or resized copies), or if `cos ≥ 0.88` and they were taken within 10 s of each other (bursts). Groups are built by union-find. A photo already in an exact group is folded into that group's representative.
- **Same scene:** leader clustering in creation-time order. A photo joins the first existing group whose leader has `cos ≥ 0.80`, otherwise it starts a new group. This avoids the chaining that union-find causes at loose thresholds. Photos already in an exact or near group are left out, so each photo appears in at most one group across all types.
- The thresholds are constants in one file (`lib/core/thresholds.dart`). They were checked on the synthetic test set described in Testing.

### Suggested keeper (a suggestion only, never a verdict)

Highest score wins: `pixels × (1 + normalisedSharpness)`. Ties go to the larger file, then the older photo. For exact copies, the oldest photo is suggested. The suggestion is shown with a ★ "Suggested keep" badge. This is a different symbol and colour from the removal mark.

## Screens and interactions (from UX research)

1. **Home:** three cards with a checkbox, a one-line explanation and a speed hint ("seconds", "a few minutes"). A big "Scan" button. A settings icon. If permission is limited (iOS limited access or Android partial access), a banner explains it and offers to change it.
2. **Scanning:** a progress bar showing "photos analysed X / Y" and the current stage. A Cancel button. The screen stays awake while scanning, and the scan runs in chunks so the UI stays smooth.
3. **Results:** one tab per scan type, each showing its group count and photo count. A sticky bottom bar shows "N photos marked · ~X MB" and a "Review" button.
4. **Group card:** a horizontal strip of thumbnails with the date, resolution and size under each one.
   - Tapping a thumbnail opens a **full-screen viewer**: swipe between the group's photos, pinch to zoom, and a separate "Mark for removal" toggle. Tapping a photo never toggles its mark.
   - The mark is a trash icon in a red circle, shown with text and not only colour.
   - Group actions: "Mark all but suggested", "Keep all" (dismisses the group, and the app remembers this), and "Clear marks".
5. **Review:** shows every marked photo with its group. Each one can be unmarked. A clear explanation sits above the button: "These N photos will be moved to the phone's trash. You can restore them for 30 days (Android: Photos/Files trash; iPhone: Recently Deleted)." On iOS a line adds that iCloud Photos syncs the removal to the user's other devices. The button says exactly what happens: "Move N photos to trash".
6. **Result:** the system dialog appears. Afterwards the app shows "Moved N" and lists any that were declined or failed. Those stay in the results.
7. **History (settings):** a log of every batch moved to trash (date, count, sizes, thumbnail ids), plus help on restoring from trash.

Accessibility: large text, high contrast, haptic feedback when marking, and dark mode.

## Safety nets (all of them, independently)

1. **Nothing is pre-marked.** A photo is only marked when the user taps a mark control or a group action.
2. **Can't remove a whole group:** the last unmarked photo in a group can't be marked. The UI explains why.
3. **Favourites are protected:** they show a ♥ badge and can't be marked.
4. **A Review screen** lists the exact set before anything happens.
5. **The OS confirmation dialog** appears every time, and the app can't skip it.
6. **Trash only:** photos go to the 30-day system trash or Recently Deleted. All removals go through one class, `SafeTrash`. On Android it only calls `moveToTrash` (and refuses below API 30). On iOS it only calls `deleteWithIds`, which goes to Recently Deleted. No other code path removes photos, and a test checks that nothing outside `SafeTrash` calls the editor.
7. **Rechecked before removal:** each photo is checked again to confirm it still exists, isn't a favourite, and its group still keeps at least one photo.
8. **History log** of what was moved.
9. **No network:** no INTERNET permission, and no networking code.

## Testing

- Dart unit tests: dHash, Hamming distance, cosine similarity, union-find, leader clustering, keeper choice, group-safety rules (can't mark the last photo or a favourite), and the SafeTrash guards.
- Model check (Python, in the build environment): run the same ONNX file on synthetic pairs and report the similarity spread. The pairs are an image vs. its resized, recompressed or slightly cropped copy, vs. a different shot of the same scene, vs. an unrelated image. These numbers set the thresholds.
- `flutter analyze`, `flutter test`, and `flutter build apk --release`, then check the APK's merged manifest for the missing INTERNET permission.

## Left to the builder

The exact widget layout and colours, the cache file format, and how work is chunked.

## Model check results (2026-12-18)

Model: `onnx-community/dinov2-small` int8-quantised ONNX (24 MB), with a Gather node added so it outputs only the CLS vector (`embedding`, [B,384]). Test images: scikit-image sample photos, run through the same preprocessing as the app.

| Pair type | n | cosine min / median / max (int8) | dHash Hamming |
|---|---|---|---|
| Near copies (re-save, half-size q40, 3% burst shift, brighten+crop) | 28 | 0.855 / 0.972 / 0.992 | 0 to 25 (re-saves and resizes ≤ 4) |
| Same scene (35% pan, 60% zoom, stereo pair) | 15 | 0.750 / 0.866 / 0.968 | 18 to 36 |
| Unrelated | 20 | -0.03 / 0.01 / 0.12 | 23 to 42 |

int8 stays within about 0.01 of fp32. With the rules above, all 28 near pairs are caught and none of the unrelated pairs match. Of the 15 scene pairs, 13 come out as same scene, 1 as a near copy (a 60% zoom) and 1 is missed (0.75, a texture-only image). The test photos are very varied, so real camera rolls will produce higher similarity between unrelated photos than this. That is why the same-scene threshold stays at a conservative 0.80.

## Addition (2026-12-18): sort by size, and videos

Harsh asked for "an option to sort them by size so that the larger images and videos can be deleted first".

- **Videos:** there is an "Include videos" switch on the home screen, on by default. Videos are only ever matched with other videos, and their lengths must be within 1 s of each other.
  - **Exact copies:** same length, same dimensions and the same frame fingerprint, then a SHA-256 of the file. The file is streamed, so large videos are never loaded into memory.
  - **Near copies:** the same rules as photos, applied to the video's thumbnail frame.
  - Videos are never put in Same scene groups.
  - The viewer shows one frame with the length. There is no playback in this version.
- **Sorting:** the Results screen has a sort menu with four orders:
  - **Most space to free** (default): the bytes freed if everything except the ★ item and favourites were removed.
  - **Largest file first**
  - **Newest first**
  - **Most items**

  Inside a group, size-based sorts put the largest item first, and the other sorts go oldest first. Filter chips (All / Photos / Videos) appear when there are video groups. Sorting and filtering never change what is marked; a test checks this.
- All safety nets apply to videos unchanged: the same marking rules, the Review screen, the system dialog and the 30-day trash.

## Addition (2026-12-18): results while scanning

Harsh asked for duplicates to show up while the rest of the library is still being analysed.

- The scan runs in the background, newest items first. Results open as soon as the first groups are found. On the results screen a banner shows progress and has a Stop button. The screen stays awake until the scan ends.
- **Refresh timing:** the first results appear after 120 items are analysed. Later refreshes wait until the analysed count has grown by 50%, and the gap between refreshes is kept between 200 and 2,000 items. Each regroup runs in a background isolate while analysis carries on.
- **Faster analysis:** the next batch's thumbnails are read and decoded while the model works on the current batch. The iCloud check now runs per batch instead of as one long pass over the whole library before anything else.
- **Safety while results change:**
  - Marks on items that drop out of every group are cleared.
  - After each refresh, no group may have all of its items marked; the suggested keeper is unmarked if needed.
  - Items moved to the trash during a scan are never brought back into the results.
  - The re-check right before removal, the Review screen and the system dialog are unchanged.
- **Stopping early:** if the scan is stopped, the results so far stay on screen with a note. A later scan is quick for items already checked, because they are cached.

## Addition (2026-12-18): mark all except ★ for the whole list

Each results tab has a "Mark all except ★ in N groups" button. It covers the groups currently shown, so it follows the active Photos/Videos filter and skips groups hidden with Keep all.

- A dialog first says how many items and roughly how many MB will be marked. Nothing is marked unless the user confirms.
- The ★ item and favourites are never marked.
- Groups found later in a running scan are not marked.
- "Clear all marks here" undoes it.
- Removal still needs the Review screen and the phone's own confirmation.

## Addition (2026-12-18): saved results and background scanning

- **Saved results:** after every change (debounced), and whenever the app goes to the background, the app saves `results.json` in its private folder. It holds the groups, item metadata (no fingerprints), the user's marks, the scan types, the sort and the filter.
  - On launch the saved results are re-checked against the library before they are shown. Items deleted elsewhere are dropped, along with groups left with fewer than 2 items. Favourites are refreshed and unmarked. No group is left fully marked.
  - A quiet re-scan then runs with the same scan types. The old results stay on screen until it finishes and are then replaced in one go, keeping marks. It is fast because already-analysed items are cached.
  - If the last scan was stopped early, the results say so.
- **Background scanning on Android:** a local plugin (`packages/scan_keepalive`, Android only) starts a foreground service of type `dataSync` for a full scan. It shows a progress notification with a Stop action and keeps the process from being frozen while the user is in other apps. The service does no work itself.
  - New permissions: `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_DATA_SYNC` and `POST_NOTIFICATIONS`. Still no `INTERNET`.
  - On Android 15+ the system caps `dataSync` services at 6 hours a day, after which the service stops and the scan simply pauses.
- **iPhone:** not yet. A grace period (`UIApplication.beginBackgroundTask`, about 30 s) needs native code in `ios/Runner`. That code is being changed on the Mac, and only the Mac can build and test it.

## Fix (2026-12-18): rescans looked inconsistent

What Harsh saw: tapping Scan cleared the previous results, then the screen sat at "8702 of 8702, in progress" for a while, and then the same results came back.

Root cause, reproduced in `test/rescan_consistency_test.dart`:
1. Every non-quiet scan wiped the visible results when it started.
2. Once everything was cached, the analysis loop never yielded to the event loop. The screen froze on its last frame and intermediate results couldn't be delivered.
3. The final step compared all 8,702 items pairwise in one isolate and reported no progress, so "N of N" stayed on screen.

The fix:
- **Results stay on screen.** If results are already showing, a scan keeps them visible and replaces them in one go when it finishes. Marks are kept. Only a first scan shows results as they're found. The Scan screen jumps straight to the results when there are some.
- **The loop yields after every batch.**
- **Grouping shows its own progress** ("Grouping similar items… 45%"). The notification updates immediately whenever the stage changes.
- **Grouping is faster.** Pairwise comparison uses SIMD (Float32x4) and is spread over (cores − 1) isolates with balanced row ranges. On 8,702 items in the 4-core build machine it went from about 17 s to about 3 s. File sizes already known are reused, not looked up again.
- **First launch after updating** from a version without saved results now rebuilds the results from the saved analysis automatically.
- **Home** always shows "View results (N groups)" when there are results, also during a scan. The Scan button reads "Scan again" once results exist.
