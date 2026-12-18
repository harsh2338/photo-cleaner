import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:photo_manager/photo_manager.dart';

import '../core/trash_logic.dart';

/// Builds the app's single [SafeTrash]. This is the ONLY file allowed to call
/// photo_manager's editor (enforced by a test).
Future<SafeTrash> createSafeTrash() async {
  var sdk = 0;
  if (Platform.isAndroid) {
    sdk = (await DeviceInfoPlugin().androidInfo).version.sdkInt;
  }
  return SafeTrash(
    isAndroid: Platform.isAndroid,
    isIOS: Platform.isIOS,
    androidSdk: sdk,
    // Android 11+: MediaStore.createTrashRequest -> system dialog -> Trash (30 days).
    androidMoveToTrash: (ids) async {
      final entities = <AssetEntity>[];
      for (final id in ids) {
        final e = await AssetEntity.fromId(id);
        if (e != null) entities.add(e);
      }
      if (entities.isEmpty) return const [];
      return PhotoManager.editor.android.moveToTrash(entities);
    },
    // iOS: PHAssetChangeRequest.deleteAssets -> system dialog -> Recently Deleted (30 days).
    iosMoveToRecentlyDeleted: (ids) => PhotoManager.editor.deleteWithIds(ids),
  );
}
