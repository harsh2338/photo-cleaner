// Times grouping on a library-sized random set: dart compile exe + run.
import 'dart:math';
import 'dart:typed_data';

import 'package:photo_cleaner/core/grouping.dart';
import 'package:photo_cleaner/core/models.dart';
import 'package:photo_cleaner/core/similarity.dart';

Future<void> main() async {
  const n = 8702;
  final r = Random(3);
  final photos = [
    for (var i = 0; i < n; i++)
      PhotoFeatures(
          id: 'p$i',
          width: 4000,
          height: 3000,
          fileSize: 3000000,
          created: DateTime(2026).add(Duration(minutes: i)),
          dhash: r.nextInt(1 << 30),
          emb: l2normalize(Float32List.fromList(List.generate(384, (_) => r.nextDouble() - 0.5))))
  ];
  final kinds = {GroupKind.exact, GroupKind.near};
  var sw = Stopwatch()..start();
  buildGroups(photos, kinds);
  print('single isolate: ${sw.elapsedMilliseconds} ms');
  sw = Stopwatch()..start();
  await buildGroupsParallel(photos, kinds, workers: 3);
  print('3 workers: ${sw.elapsedMilliseconds} ms');
}
