import 'models.dart';

/// Current facts about a marked photo, re-read just before removal.
class LiveState {
  LiveState({required this.exists, required this.favorite});
  final bool exists;
  final bool favorite;
}

class Revalidation {
  Revalidation(this.ok, this.dropped);

  /// Photos that are still safe to send to the trash.
  final List<String> ok;

  /// Photo id -> human-readable reason it was dropped.
  final Map<String, String> dropped;
}

/// Re-checks every marked photo right before removal: it must still exist, not
/// be a favourite, and its group must keep at least one existing, unmarked
/// photo. (Safety net 7 in the design.)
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
      // Keep the suggested photo (or the first) so the group is never emptied.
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

/// The only route by which photos leave the library. It sends them to the
/// system trash (Android 11+) or Recently Deleted (iOS), both recoverable for
/// 30 days, and both show the system's own confirmation dialog.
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

  /// Must call MediaStore.createTrashRequest (photo_manager `moveToTrash`).
  final Future<List<String>> Function(List<String> ids) androidMoveToTrash;

  /// Must call PHAssetChangeRequest.deleteAssets (goes to Recently Deleted).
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
    // Only count ids we actually asked for.
    final asked = ids.toSet();
    return TrashResult(ids, moved.where(asked.contains).toSet());
  }
}
