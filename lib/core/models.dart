import 'dart:typed_data';

class PhotoFeatures {
  PhotoFeatures({
    required this.id,
    required this.width,
    required this.height,
    required this.fileSize,
    required this.created,
    this.favorite = false,
    this.dhash,
    this.emb,
    this.sha,
    this.sharpness = 0,
    this.isVideo = false,
    this.durationSec = 0,
  });

  final String id;
  final int width;
  final int height;
  final int fileSize;
  final DateTime created;
  final bool favorite;
  int? dhash;
  Float32List? emb;
  String? sha;
  double sharpness;

  final bool isVideo;
  final int durationSec;

  int get pixels => width * height;

  PhotoFeatures withFileSize(int size) => PhotoFeatures(
      id: id,
      width: width,
      height: height,
      fileSize: size,
      created: created,
      favorite: favorite,
      dhash: dhash,
      emb: emb,
      sha: sha,
      sharpness: sharpness,
      isVideo: isVideo,
      durationSec: durationSec);
}

enum GroupKind { exact, near, scene }

extension GroupKindText on GroupKind {
  String get title => switch (this) {
        GroupKind.exact => 'Exact copies',
        GroupKind.near => 'Near copies',
        GroupKind.scene => 'Same scene',
      };
}

class PhotoGroup {
  PhotoGroup({required this.kind, required this.ids, required this.suggestedKeepId});

  final GroupKind kind;
  final List<String> ids;
  final String suggestedKeepId;

  String get key => '${kind.name}:${([...ids]..sort()).join(',')}';
}
