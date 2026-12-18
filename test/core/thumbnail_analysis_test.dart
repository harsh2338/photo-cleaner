import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:photo_cleaner/core/hashing.dart';
import 'package:photo_cleaner/core/thumbnail_analysis.dart';

img.Image scene(int w, int h) {
  final im = img.Image(width: w, height: h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      im.setPixelRgb(x, y, (x * 255 ~/ w), (y * 255 ~/ h), ((x + y) % 64) * 4);
    }
  }
  img.fillCircle(im, x: w ~/ 3, y: h ~/ 2, radius: h ~/ 5, color: img.ColorRgb8(250, 250, 20));
  return im;
}

void main() {
  test('tensor has NCHW shape and ImageNet normalisation', () {
    final t = dinoTensor(img.Image(width: 320, height: 240)); // all black
    expect(t.length, 3 * 224 * 224);
    expect(t[0], closeTo(-0.485 / 0.229, 1e-4));
    expect(t[224 * 224], closeTo(-0.456 / 0.224, 1e-4));
    expect(t[2 * 224 * 224], closeTo(-0.406 / 0.225, 1e-4));
  });

  test('recompressed, resized copy keeps a close dHash', () {
    final a = scene(320, 240);
    final b = img.copyResize(a, width: 200, height: 150);
    final ra = analyzeThumbnail(img.encodeJpg(a, quality: 95), wantTensor: false)!;
    final rb = analyzeThumbnail(img.encodeJpg(b, quality: 40), wantTensor: false)!;
    expect(hamming(ra.dhash, rb.dhash), lessThanOrEqualTo(6));
    expect(ra.tensor, isNull);
  });

  test('blurred copy is less sharp', () {
    final a = scene(320, 240);
    final blurred = img.gaussianBlur(a.clone(), radius: 4);
    final ra = analyzeThumbnail(img.encodeJpg(a), wantTensor: true)!;
    final rb = analyzeThumbnail(img.encodeJpg(blurred), wantTensor: true)!;
    expect(rb.sharpness, lessThan(ra.sharpness));
    expect(ra.tensor!.length, 3 * 224 * 224);
  });

  test('undecodable bytes return null', () {
    expect(analyzeThumbnail(img.encodeJpg(scene(10, 10)).sublist(0, 20), wantTensor: false), isNull);
  });
}
