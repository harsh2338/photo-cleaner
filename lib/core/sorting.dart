import 'models.dart';

enum SortMode { mostSpace, largestFile, newest, mostItems }

extension SortModeText on SortMode {
  String get label => switch (this) {
        SortMode.mostSpace => 'Most space to free',
        SortMode.largestFile => 'Largest file first',
        SortMode.newest => 'Newest first',
        SortMode.mostItems => 'Most items',
      };
}

enum MediaFilter { all, photos, videos }

extension MediaFilterText on MediaFilter {
  String get label => switch (this) {
        MediaFilter.all => 'All',
        MediaFilter.photos => 'Photos',
        MediaFilter.videos => 'Videos',
      };
}

int _size(Map<String, PhotoFeatures> f, String id) => f[id]?.fileSize ?? 0;

/// Bytes freed if every item except the suggested keeper were removed.
/// Favourites are protected, so they never count.
int reclaimableBytes(PhotoGroup g, Map<String, PhotoFeatures> f) {
  var total = 0;
  for (final id in g.ids) {
    if (id == g.suggestedKeepId || (f[id]?.favorite ?? true)) continue;
    total += _size(f, id);
  }
  return total;
}

bool groupIsVideo(PhotoGroup g, Map<String, PhotoFeatures> f) => f[g.ids.first]?.isVideo ?? false;

/// Returns a new list; the groups and the user's marks are not touched.
List<PhotoGroup> sortAndFilter(
  List<PhotoGroup> groups,
  Map<String, PhotoFeatures> f,
  SortMode mode, {
  MediaFilter filter = MediaFilter.all,
}) {
  final out = [
    for (final g in groups)
      if (filter == MediaFilter.all || (filter == MediaFilter.videos) == groupIsVideo(g, f)) g
  ];
  int largest(PhotoGroup g) => g.ids.fold(0, (m, id) => _size(f, id) > m ? _size(f, id) : m);
  DateTime newest(PhotoGroup g) => g.ids
      .map((id) => f[id]?.created ?? DateTime(0))
      .reduce((a, b) => a.isAfter(b) ? a : b);
  int cmp(PhotoGroup a, PhotoGroup b) => switch (mode) {
        SortMode.mostSpace => reclaimableBytes(b, f).compareTo(reclaimableBytes(a, f)),
        SortMode.largestFile => largest(b).compareTo(largest(a)),
        SortMode.newest => newest(b).compareTo(newest(a)),
        SortMode.mostItems => b.ids.length.compareTo(a.ids.length),
      };
  // Stable: ties keep their earlier order.
  final indexed = out.asMap().entries.toList()
    ..sort((x, y) {
      final c = cmp(x.value, y.value);
      return c != 0 ? c : x.key.compareTo(y.key);
    });
  return [for (final e in indexed) e.value];
}

/// Order of items inside a group: largest first for size-based sorts,
/// otherwise oldest first (so bursts read in order).
List<String> orderedIds(PhotoGroup g, Map<String, PhotoFeatures> f, SortMode mode) {
  final ids = [...g.ids];
  if (mode == SortMode.mostSpace || mode == SortMode.largestFile) {
    ids.sort((a, b) => _size(f, b).compareTo(_size(f, a)));
  } else {
    ids.sort((a, b) => (f[a]?.created ?? DateTime(0)).compareTo(f[b]?.created ?? DateTime(0)));
  }
  return ids;
}
