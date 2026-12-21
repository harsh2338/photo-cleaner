import 'dart:typed_data';

int dHash(Uint8List gray9x8) {
  if (gray9x8.length != 72) {
    throw ArgumentError('dHash expects 72 bytes (9x8), got ${gray9x8.length}');
  }
  var hash = 0;
  var bit = 0;
  for (var y = 0; y < 8; y++) {
    for (var x = 0; x < 8; x++) {
      if (gray9x8[y * 9 + x] > gray9x8[y * 9 + x + 1]) {
        hash |= (1 << bit);
      }
      bit++;
    }
  }
  return hash;
}

int hamming(int a, int b) {
  var x = a ^ b;
  var count = 0;
  while (x != 0) {
    x &= x - 1;
    count++;
  }
  return count;
}

double laplacianVariance(Uint8List gray, int w, int h) {
  if (w < 3 || h < 3) return 0;
  var sum = 0.0;
  var sumSq = 0.0;
  var n = 0;
  for (var y = 1; y < h - 1; y++) {
    for (var x = 1; x < w - 1; x++) {
      final i = y * w + x;
      final v = 4 * gray[i] - gray[i - 1] - gray[i + 1] - gray[i - w] - gray[i + w];
      sum += v;
      sumSq += v * v;
      n++;
    }
  }
  final mean = sum / n;
  return sumSq / n - mean * mean;
}
