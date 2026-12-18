import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// What we remember about one photo between scans.
class CachedFeatures {
  CachedFeatures({required this.modified, this.dhash, this.sharpness = 0, this.emb, this.sha});
  final int modified; // seconds since epoch of the photo's last change
  int? dhash;
  double sharpness;
  Float32List? emb;
  String? sha;
}

/// Compact binary cache stored in the app's private folder, so re-scans only
/// analyse new or changed photos. Never leaves the phone.
class FeatureCache {
  FeatureCache(this.file);
  final File file;
  final Map<String, CachedFeatures> entries = {};

  static const _magic = 0x50434331; // "PCC1"

  Future<void> load() async {
    entries.clear();
    if (!await file.exists()) return;
    try {
      final bytes = await file.readAsBytes();
      final d = ByteData.sublistView(bytes);
      var o = 0;
      if (d.getUint32(o) != _magic) return;
      o += 4;
      final n = d.getUint32(o);
      o += 4;
      for (var i = 0; i < n; i++) {
        final idLen = d.getUint16(o);
        o += 2;
        final id = utf8.decode(bytes.sublist(o, o + idLen));
        o += idLen;
        final modified = d.getInt64(o);
        o += 8;
        final flags = d.getUint8(o);
        o += 1;
        final sharp = d.getFloat64(o);
        o += 8;
        int? dh;
        if (flags & 1 != 0) {
          dh = d.getInt64(o);
          o += 8;
        }
        String? sha;
        if (flags & 2 != 0) {
          sha = ascii.decode(bytes.sublist(o, o + 64));
          o += 64;
        }
        Float32List? emb;
        if (flags & 4 != 0) {
          final len = d.getUint16(o);
          o += 2;
          emb = Float32List(len);
          for (var k = 0; k < len; k++) {
            emb[k] = d.getFloat32(o);
            o += 4;
          }
        }
        entries[id] = CachedFeatures(modified: modified, dhash: dh, sharpness: sharp, emb: emb, sha: sha);
      }
    } catch (_) {
      entries.clear(); // A damaged cache just means a slower next scan.
    }
  }

  Future<void> save() async {
    final b = BytesBuilder(copy: false);
    final head = ByteData(8)
      ..setUint32(0, _magic)
      ..setUint32(4, entries.length);
    b.add(head.buffer.asUint8List());
    entries.forEach((id, e) {
      final idBytes = utf8.encode(id);
      final flags = (e.dhash != null ? 1 : 0) | (e.sha != null ? 2 : 0) | (e.emb != null ? 4 : 0);
      final size = 2 + idBytes.length + 8 + 1 + 8 +
          (e.dhash != null ? 8 : 0) + (e.sha != null ? 64 : 0) + (e.emb != null ? 2 + 4 * e.emb!.length : 0);
      final d = ByteData(size);
      var o = 0;
      d.setUint16(o, idBytes.length);
      o += 2;
      for (final x in idBytes) {
        d.setUint8(o++, x);
      }
      d.setInt64(o, e.modified);
      o += 8;
      d.setUint8(o, flags);
      o += 1;
      d.setFloat64(o, e.sharpness);
      o += 8;
      if (e.dhash != null) {
        d.setInt64(o, e.dhash!);
        o += 8;
      }
      if (e.sha != null) {
        for (final x in ascii.encode(e.sha!)) {
          d.setUint8(o++, x);
        }
      }
      if (e.emb != null) {
        d.setUint16(o, e.emb!.length);
        o += 2;
        for (final v in e.emb!) {
          d.setFloat32(o, v);
          o += 4;
        }
      }
      b.add(d.buffer.asUint8List());
    });
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsBytes(b.takeBytes(), flush: true);
    await tmp.rename(file.path);
  }
}
