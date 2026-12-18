import 'models.dart';

enum MarkResult { marked, unmarked, lastInGroup, favorite }

/// What the user has marked for removal. Nothing is ever marked unless the
/// user does it, and safety rules are enforced here, not in the UI.
class Selection {
  final Set<String> _marked = {};
  final Set<String> dismissedGroups = {};

  Set<String> get marked => Set.unmodifiable(_marked);
  bool isMarked(String id) => _marked.contains(id);

  /// Whether [id] may be marked: not a favourite, and at least one other photo
  /// in the group stays unmarked.
  bool canMark(PhotoGroup g, String id, Map<String, PhotoFeatures> f) {
    if (f[id]?.favorite ?? true) return false;
    final unmarkedOthers = g.ids.where((x) => x != id && !_marked.contains(x)).length;
    return unmarkedOthers >= 1;
  }

  MarkResult toggle(PhotoGroup g, String id, Map<String, PhotoFeatures> f) {
    if (_marked.remove(id)) return MarkResult.unmarked;
    if (f[id]?.favorite ?? true) return MarkResult.favorite;
    if (!canMark(g, id, f)) return MarkResult.lastInGroup;
    _marked.add(id);
    return MarkResult.marked;
  }

  /// Marks every photo except the suggested keeper and favourites.
  int markAllButSuggested(PhotoGroup g, Map<String, PhotoFeatures> f) {
    var n = 0;
    for (final id in g.ids) {
      if (id == g.suggestedKeepId || _marked.contains(id)) continue;
      if (canMark(g, id, f)) {
        _marked.add(id);
        n++;
      }
    }
    return n;
  }

  void clear(PhotoGroup g) => _marked.removeAll(g.ids);

  void keepAll(PhotoGroup g) {
    clear(g);
    dismissedGroups.add(g.key);
  }

  void restoreGroup(PhotoGroup g) => dismissedGroups.remove(g.key);

  void unmark(String id) => _marked.remove(id);
  void forgetMoved(Iterable<String> ids) => _marked.removeAll(ids);

  int markedBytes(Map<String, PhotoFeatures> f) =>
      _marked.fold(0, (s, id) => s + (f[id]?.fileSize ?? 0));
}
