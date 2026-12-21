import 'models.dart';

class LiveState {
  LiveState({required this.exists, required this.favorite});
  final bool exists;
  final bool favorite;
}

class Revalidation {
  Revalidation(this.ok, this.dropped);

  final List<String> ok;

  final Map<String, String> dropped;
}

Revalidation revalidate(
  Set<String> marked,
  List<PhotoGroup> groups,
  Map<String, LiveState> live,
) {
  final ok = <String>[];
  final dropped = <String, String>{};
  final candidate = <String>{};
  for (final id in marked) {
    final s = live[id];
    if (s == null || !s.exists) {
      dropped[id] = 'No longer in your library';
    } else if (s.favorite) {
      dropped[id] = 'Marked as a favourite';
    } else {
      candidate.add(id);
    }
  }
  for (final g in groups) {
    final inGroup = g.ids.where(candidate.contains).toList();
    if (inGroup.isEmpty) continue;
    final keepers = g.ids.where((id) => !candidate.contains(id) && (live[id]?.exists ?? false));
    if (keepers.isEmpty) {
      final spare = inGroup.contains(g.suggestedKeepId) ? g.suggestedKeepId : inGroup.first;
      candidate.remove(spare);
      dropped[spare] = 'Kept so at least one photo of this group stays';
    }
  }
  for (final id in marked) {
    if (candidate.contains(id)) ok.add(id);
  }
  return Revalidation(ok, dropped);
}

class TrashResult {
  TrashResult(this.requested, this.moved);
  final List<String> requested;
  final Set<String> moved;
  List<String> get notMoved => [for (final id in requested) if (!moved.contains(id)) id];
}

class SafeTrash {
  SafeTrash({
    required this.isAndroid,
    required this.isIOS,
    required this.androidSdk,
    required this.androidMoveToTrash,
    required this.iosMoveToRecentlyDeleted,
  });

  final bool isAndroid;
  final bool isIOS;
  final int androidSdk;

  final Future<List<String>> Function(List<String> ids) androidMoveToTrash;

  final Future<List<String>> Function(List<String> ids) iosMoveToRecentlyDeleted;

  Future<TrashResult> moveToTrash(List<String> ids) async {
    if (ids.isEmpty) return TrashResult(const [], const {});
    List<String> moved;
    if (isAndroid) {
      if (androidSdk < 30) {
        throw UnsupportedError('Android $androidSdk has no system trash; refusing to remove photos.');
      }
      moved = await androidMoveToTrash(ids);
    } else if (isIOS) {
      moved = await iosMoveToRecentlyDeleted(ids);
    } else {
      throw UnsupportedError('Removing photos is only supported on Android and iOS.');
    }
    final asked = ids.toSet();
    return TrashResult(ids, moved.where(asked.contains).toSet());
  }
}
