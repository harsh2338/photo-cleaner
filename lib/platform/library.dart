import 'dart:io';
import 'dart:typed_data';

import 'package:photo_manager/photo_manager.dart';

class PhotoLibrary {
  static const _permOption = PermissionRequestOption(
    androidPermission: AndroidPermission(type: RequestType.common, mediaLocation: false),
  );

  Future<PermissionState> requestPermission() =>
      PhotoManager.requestPermissionExtend(requestOption: _permOption);

  Future<void> openSettings() => PhotoManager.openSetting();

  Future<void> presentLimitedPicker() => PhotoManager.presentLimited();

  Future<List<AssetEntity>> allMedia({required bool includeVideos}) async {
    final paths = await PhotoManager.getAssetPathList(
      type: includeVideos ? RequestType.common : RequestType.image,
      onlyAll: true,
      filterOption: FilterOptionGroup(
        orders: [const OrderOption(type: OrderOptionType.createDate, asc: false)],
      ),
    );
    if (paths.isEmpty) return [];
    final all = paths.first;
    final count = await all.assetCountAsync;
    final out = <AssetEntity>[];
    const page = 500;
    for (var start = 0; start < count; start += page) {
      final end = (start + page) > count ? count : start + page;
      out.addAll(await all.getAssetListRange(start: start, end: end));
    }
    return out;
  }

  Future<bool> isOnDevice(AssetEntity e) async {
    if (!Platform.isIOS) return true;
    return e.isLocallyAvailable(isOrigin: true);
  }

  Future<Uint8List?> thumbnail(AssetEntity e, {int size = 320}) =>
      e.thumbnailDataWithSize(ThumbnailSize(size, size), quality: 90);

  Future<File?> originalFile(AssetEntity e) => e.originFile;

  Future<int> fileSize(AssetEntity e) async {
    try {
      final f = await e.originFile;
      if (f == null) return 0;
      return await f.length();
    } catch (_) {
      return 0;
    }
  }
}
