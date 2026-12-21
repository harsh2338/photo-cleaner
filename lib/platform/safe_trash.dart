import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:photo_manager/photo_manager.dart';

import '../core/trash_logic.dart';

Future<SafeTrash> createSafeTrash() async {
  var sdk = 0;
  if (Platform.isAndroid) {
    sdk = (await DeviceInfoPlugin().androidInfo).version.sdkInt;
  }
  return SafeTrash(
    isAndroid: Platform.isAndroid,
    isIOS: Platform.isIOS,
    androidSdk: sdk,
    androidMoveToTrash: (ids) async {
      final entities = <AssetEntity>[];
      for (final id in ids) {
        final e = await AssetEntity.fromId(id);
        if (e != null) entities.add(e);
      }
      if (entities.isEmpty) return const [];
      return PhotoManager.editor.android.moveToTrash(entities);
    },
    iosMoveToRecentlyDeleted: (ids) => PhotoManager.editor.deleteWithIds(ids),
  );
}
