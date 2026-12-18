import 'dart:math' as math;
import 'dart:typed_data';

/// Returns a unit-length copy of [v] (or zeros if [v] is all zeros).
Float32List l2normalize(Float32List v) {
  var s = 0.0;
  for (final x in v) {
    s += x * x;
  }
  final out = Float32List(v.length);
  if (s == 0) return out;
  final inv = 1 / math.sqrt(s);
  for (var i = 0; i < v.length; i++) {
    out[i] = v[i] * inv;
  }
  return out;
}

/// Cosine similarity of two already L2-normalised vectors (a dot product).
double cosine(Float32List a, Float32List b) {
  if (a.length != b.length) {
    throw ArgumentError('Vector lengths differ: ${a.length} vs ${b.length}');
  }
  var s = 0.0;
  for (var i = 0; i < a.length; i++) {
    s += a[i] * b[i];
  }
  return s;
}
