import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/models.dart';
import 'format.dart';
import 'photo_widgets.dart';

/// Full-screen compare: swipe between photos in a group, pinch to zoom. Tapping
/// the photo never marks it; marking uses the separate button below.
class ViewerScreen extends StatefulWidget {
  const ViewerScreen(
      {super.key, required this.state, required this.group, required this.ids, required this.initial});
  final AppState state;
  final PhotoGroup group;

  /// The group's items in the order shown on the results screen.
  final List<String> ids;
  final int initial;

  @override
  State<ViewerScreen> createState() => _ViewerScreenState();
}

class _ViewerScreenState extends State<ViewerScreen> {
  late final PageController _pc = PageController(initialPage: widget.initial);
  late int _index = widget.initial;

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final g = widget.group;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        final ids = widget.ids;
        final id = ids[_index];
        final f = s.features[id];
        final marked = s.selection.isMarked(id);
        final canMark = s.selection.canMark(g, id, s.features);
        final cs = Theme.of(context).colorScheme;
        return Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
            title: Text('${_index + 1} of ${ids.length}'),
          ),
          body: Column(children: [
            Expanded(
              child: PageView.builder(
                controller: _pc,
                itemCount: ids.length,
                onPageChanged: (i) => setState(() => _index = i),
                itemBuilder: (_, i) => InteractiveViewer(
                  maxScale: 6,
                  child: Stack(alignment: Alignment.center, children: [
                    Center(child: PhotoThumb(state: s, id: ids[i], size: 1600, fit: BoxFit.contain)),
                    if (s.features[ids[i]]?.isVideo ?? false)
                      const Icon(Icons.play_circle_outline, size: 72, color: Colors.white70),
                  ]),
                ),
              ),
            ),
            Container(
              color: Colors.black,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: SafeArea(
                top: false,
                child: Column(children: [
                  Row(children: [
                    if (g.suggestedKeepId == id) ...[const SuggestedBadge(), const SizedBox(width: 8)],
                    if (f?.favorite ?? false) ...[
                      const Icon(Icons.favorite, color: Colors.pinkAccent, size: 18),
                      const SizedBox(width: 8),
                    ],
                    if (f != null)
                      Expanded(
                        child: Text(
                          '${f.isVideo ? 'Video ${formatDuration(f.durationSec)} (one frame shown) · ' : ''}'
                          '${formatDate(f.created)} · ${f.width}×${f.height} · ${formatBytes(f.fileSize)}',
                          style: const TextStyle(color: Colors.white70),
                        ),
                      ),
                  ]),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: marked
                        ? FilledButton.icon(
                            style: FilledButton.styleFrom(backgroundColor: cs.error, foregroundColor: cs.onError),
                            icon: const Icon(Icons.undo),
                            label: const Text('Marked for removal · tap to undo'),
                            onPressed: () => reportMark(context, s.toggleMark(g, id)),
                          )
                        : OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(foregroundColor: Colors.white),
                            icon: const Icon(Icons.delete_outline),
                            label: Text(canMark
                                ? 'Mark for removal'
                                : (f?.favorite ?? false)
                                    ? 'Favourite · protected'
                                    : 'Last photo in group · always kept'),
                            onPressed: () => reportMark(context, s.toggleMark(g, id)),
                          ),
                  ),
                ]),
              ),
            ),
          ]),
        );
      },
    );
  }
}
