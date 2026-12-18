import 'dart:typed_data';

import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';

import '../core/similarity.dart';
import '../core/thumbnail_analysis.dart';

/// Runs the bundled DINOv2-Small model on the phone. No network involved: the
/// model file ships inside the app.
class Embedder {
  static const assetPath = 'assets/models/dinov2_small.onnx';
  static const dim = 384;

  OrtSession? _session;
  late String _input;
  late String _output;

  Future<void> load() async {
    if (_session != null) return;
    final s = await OnnxRuntime().createSessionFromAsset(assetPath);
    _input = s.inputNames.first;
    _output = s.outputNames.contains('embedding') ? 'embedding' : s.outputNames.first;
    _session = s;
  }

  /// [tensors] are 3x224x224 inputs from [dinoTensor]. Returns one
  /// L2-normalised 384-d vector per input.
  Future<List<Float32List>> embedBatch(List<Float32List> tensors) async {
    final s = _session;
    if (s == null) throw StateError('Embedder.load() not called');
    if (tensors.isEmpty) return const [];
    const per = 3 * dinoSize * dinoSize;
    final flat = Float32List(per * tensors.length);
    for (var i = 0; i < tensors.length; i++) {
      flat.setAll(i * per, tensors[i]);
    }
    final input = await OrtValue.fromList(flat, [tensors.length, 3, dinoSize, dinoSize]);
    try {
      final outputs = await s.run({_input: input});
      try {
        final out = outputs[_output]!;
        final data = await out.asFlattenedList();
        final shape = out.shape;
        // Either [B, 384] or [B, tokens, 384] (take the CLS token).
        final stride = shape.length == 3 ? shape[1] * shape[2] : dim;
        return [
          for (var b = 0; b < tensors.length; b++)
            l2normalize(Float32List.fromList([
              for (var k = 0; k < dim; k++) (data[b * stride + k] as num).toDouble(),
            ])),
        ];
      } finally {
        for (final v in outputs.values) {
          await v.dispose();
        }
      }
    } finally {
      await input.dispose();
    }
  }

  Future<void> close() async {
    await _session?.close();
    _session = null;
  }
}
