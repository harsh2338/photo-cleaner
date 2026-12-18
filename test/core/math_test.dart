import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:photo_cleaner/core/hashing.dart';
import 'package:photo_cleaner/core/similarity.dart';

Uint8List gradient({bool inverted = false}) {
  final g = Uint8List(72);
  for (var y = 0; y < 8; y++) {
    for (var x = 0; x < 9; x++) {
      g[y * 9 + x] = inverted ? x * 20 : 200 - x * 20;
    }
  }
  return g;
}

void main() {
  test('identical images hash identically', () {
    expect(hamming(dHash(gradient()), dHash(gradient())), 0);
  });

  test('inverted gradient differs in all 64 bits', () {
    expect(hamming(dHash(gradient()), dHash(gradient(inverted: true))), 64);
  });

  test('dHash rejects wrong size', () {
    expect(() => dHash(Uint8List(10)), throwsArgumentError);
  });

  test('cosine of a vector with itself is 1, orthogonal is 0', () {
    final a = l2normalize(Float32List.fromList([3, 4, 0]));
    final b = l2normalize(Float32List.fromList([0, 0, 2]));
    expect(cosine(a, a), closeTo(1, 1e-6));
    expect(cosine(a, b), closeTo(0, 1e-6));
  });

  test('flat image is less sharp than a checkerboard', () {
    const w = 16, h = 16;
    final flat = Uint8List(w * h)..fillRange(0, w * h, 128);
    final checker = Uint8List(w * h);
    for (var i = 0; i < w * h; i++) {
      checker[i] = ((i % w) + (i ~/ w)).isEven ? 0 : 255;
    }
    expect(laplacianVariance(flat, w, h), 0);
    expect(laplacianVariance(checker, w, h), greaterThan(1000));
  });
}
