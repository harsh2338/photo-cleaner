import 'dart:typed_data';

/// Everything the matcher knows about one photo.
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

  int get pixels => width * height;
}

enum GroupKind { exact, near, scene }

extension GroupKindText on GroupKind {
  String get title => switch (this) {
        GroupKind.exact => 'Exact copies',
        GroupKind.near => 'Near copies',
        GroupKind.scene => 'Same scene',
      };
}

/// A set of photos that look alike, with a suggested photo to keep.
class PhotoGroup {
  PhotoGroup({required this.kind, required this.ids, required this.suggestedKeepId});

  final GroupKind kind;
  final List<String> ids;
  final String suggestedKeepId;

  /// Stable key used to remember "Keep all" decisions across scans.
  String get key => '${kind.name}:${([...ids]..sort()).join(',')}';
}
