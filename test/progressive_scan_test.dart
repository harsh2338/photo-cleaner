import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:photo_cleaner/app_state.dart';
import 'package:photo_cleaner/core/models.dart';
import 'package:photo_cleaner/core/similarity.dart';
import 'package:photo_cleaner/platform/embedder.dart';
import 'package:photo_cleaner/platform/library.dart';
import 'package:photo_manager/photo_manager.dart';

/// 400 photos, newest first; photo 2k and 2k+1 are identical images.
class FakeLibrary extends PhotoLibrary {
  FakeLibrary(this.count);
  final int count;
  final Map<int, Uint8List> _jpegs = {};

  @override
  Future<List<AssetEntity>> allMedia({required bool includeVideos}) async => [
        for (var i = 0; i < count; i++)
          AssetEntity(id: 'p$i', typeInt: 1, width: 64, height: 48, createDateSecond: 2000000000 - i * 100),
      ];

  @override
  Future<bool> isOnDevice(AssetEntity e) async => true;

  @override
  Future<Uint8List?> thumbnail(AssetEntity e, {int size = 320}) async {
    final pair = int.parse(e.id.substring(1)) ~/ 2;
    return _jpegs[pair] ??= () {
      final r = math.Random(pair);
      final im = img.Image(width: 64, height: 48);
      for (final p in im) {
        p
          ..r = r.nextInt(256)
          ..g = r.nextInt(256)
          ..b = r.nextInt(256);
      }
      return img.encodeJpg(im);
    }();
  }

  @override
  Future<File?> originalFile(AssetEntity e) async => null;

  @override
  Future<int> fileSize(AssetEntity e) async => 1000;
}

/// Turns the model input into a small vector: identical images give
/// identical vectors, random images give unrelated ones.
class FakeEmbedder extends Embedder {
  @override
  Future<void> load() async {}

  @override
  Future<List<Float32List>> embedBatch(List<Float32List> tensors) async => [
        for (final t in tensors)
          l2normalize(Float32List.fromList([
            for (var k = 0; k < 64; k++) t[k * 2311 % t.length] - t[(k * 7919 + 13) % t.length],
          ])),
      ];
}

void main() {
  test('results appear while the scan is still running, newest first, and the scan completes', () async {
    final dir = await Directory.systemTemp.createTemp();
    final s = AppState(library: FakeLibrary(400), embedder: FakeEmbedder());
    await s.initStorage(dir);
    s.chosenKinds
      ..clear()
      ..add(GroupKind.near);

    int? doneAtFirstResults;
    Set<String>? firstGroupIds;
    s.addListener(() {
      if (doneAtFirstResults == null && s.groups.isNotEmpty) {
        doneAtFirstResults = s.done;
        firstGroupIds = {for (final g in s.groups) ...g.ids};
      }
    });

    final ok = await s.scan();
    expect(ok, isTrue);
    expect(s.scanFinished, isTrue);
    expect(doneAtFirstResults, isNotNull);
    expect(doneAtFirstResults!, lessThan(400)); // shown before the scan ended
    // The first results come from the newest photos.
    expect(firstGroupIds!.every((id) => int.parse(id.substring(1)) < doneAtFirstResults!), isTrue);
    expect(s.groups.length, 200);
    expect(s.selection.marked, isEmpty); // nothing marked by the app
  });

  test('a second scan reuses the cache', () async {
    final dir = await Directory.systemTemp.createTemp();
    final emb = _CountingEmbedder();
    final s = AppState(library: FakeLibrary(60), embedder: emb);
    await s.initStorage(dir);
    await s.scan();
    final first = emb.calls;
    await s.scan();
    expect(first, greaterThan(0));
    expect(emb.calls, first); // nothing re-analysed
    expect(s.groups.length, 30);
  });
}

class _CountingEmbedder extends FakeEmbedder {
  int calls = 0;
  @override
  Future<List<Float32List>> embedBatch(List<Float32List> tensors) {
    calls += tensors.length;
    return super.embedBatch(tensors);
  }
}
