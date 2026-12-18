import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'hashing.dart';

/// Results of analysing one local thumbnail. Pure Dart, safe to run in an
/// isolate.
class ThumbAnalysis {
  ThumbAnalysis(this.dhash, this.sharpness, this.tensor);
  final int dhash;
  final double sharpness;

  /// 1x3x224x224 float32 tensor for DINOv2, or null when not requested.
  final Float32List? tensor;
}

const _mean = [0.485, 0.456, 0.406];
const _std = [0.229, 0.224, 0.225];
const dinoSize = 224;

Uint8List _gray(img.Image im) {
  final out = Uint8List(im.width * im.height);
  var i = 0;
  for (final p in im) {
    out[i++] = (0.299 * p.r + 0.587 * p.g + 0.114 * p.b).round().clamp(0, 255);
  }
  return out;
}

/// Resize so the short side is 256, centre-crop 224x224, ImageNet-normalise,
/// and lay out as NCHW.
Float32List dinoTensor(img.Image src) {
  final shortSide = src.width < src.height ? src.width : src.height;
  final scale = 256 / shortSide;
  final resized = img.copyResize(src,
      width: (src.width * scale).round(),
      height: (src.height * scale).round(),
      interpolation: img.Interpolation.linear);
  final x0 = (resized.width - dinoSize) ~/ 2;
  final y0 = (resized.height - dinoSize) ~/ 2;
  final out = Float32List(3 * dinoSize * dinoSize);
  const plane = dinoSize * dinoSize;
  for (var y = 0; y < dinoSize; y++) {
    for (var x = 0; x < dinoSize; x++) {
      final p = resized.getPixel(x0 + x, y0 + y);
      final i = y * dinoSize + x;
      out[i] = ((p.r / 255) - _mean[0]) / _std[0];
      out[plane + i] = ((p.g / 255) - _mean[1]) / _std[1];
      out[2 * plane + i] = ((p.b / 255) - _mean[2]) / _std[2];
    }
  }
  return out;
}

/// Decodes a thumbnail and computes dHash, sharpness and (optionally) the
/// model input. Returns null if the bytes can't be decoded.
ThumbAnalysis? analyzeThumbnail(Uint8List encoded, {required bool wantTensor}) {
  final decoded = img.decodeImage(encoded);
  if (decoded == null) return null;
  final im = decoded.numChannels == 3 ? decoded : decoded.convert(numChannels: 3);
  final small = img.copyResize(im, width: 9, height: 8, interpolation: img.Interpolation.average);
  final hash = dHash(_gray(small));
  final shortSide = im.width < im.height ? im.width : im.height;
  final s = 128 / shortSide;
  final mid = s < 1
      ? img.copyResize(im,
          width: (im.width * s).round(), height: (im.height * s).round(), interpolation: img.Interpolation.average)
      : im;
  final sharp = laplacianVariance(_gray(mid), mid.width, mid.height);
  return ThumbAnalysis(hash, sharp, wantTensor ? dinoTensor(im) : null);
}
