
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../core/models.dart';
import '../core/selection.dart';
import 'format.dart';

/// Loads a local thumbnail through [AppState] (never from the network).
class PhotoThumb extends StatelessWidget {
  const PhotoThumb({super.key, required this.state, required this.id, this.size = 320, this.fit = BoxFit.cover});
  final AppState state;
  final String id;
  final int size;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List?>(
      future: state.thumb(id, size: size),
      builder: (context, snap) {
        final b = snap.data;
        if (b == null) {
          return Container(color: Theme.of(context).colorScheme.surfaceContainerHighest);
        }
        return Image.memory(b, fit: fit, gaplessPlayback: true);
      },
    );
  }
}

/// Explains why a mark was refused, and gives a small haptic tick on success.
void reportMark(BuildContext context, MarkResult r) {
  switch (r) {
    case MarkResult.marked:
    case MarkResult.unmarked:
      HapticFeedback.selectionClick();
    case MarkResult.lastInGroup:
      HapticFeedback.heavyImpact();
      _snack(context, 'At least one photo in each group is always kept.');
    case MarkResult.favorite:
      HapticFeedback.heavyImpact();
      _snack(context, 'Favourites are protected and can\'t be removed here.');
  }
}

void _snack(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 2)));
}

class SuggestedBadge extends StatelessWidget {
  const SuggestedBadge({super.key});
  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Suggested to keep',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(color: Colors.amber.shade600, borderRadius: BorderRadius.circular(10)),
        child: const Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.star, size: 14, color: Colors.black),
          SizedBox(width: 2),
          Text('Keep', style: TextStyle(fontSize: 11, color: Colors.black, fontWeight: FontWeight.w600)),
        ]),
      ),
    );
  }
}

/// The removal mark: a trash icon in a red circle when marked. Distinct from
/// the star used for the suggested keeper.
class MarkButton extends StatelessWidget {
  const MarkButton({super.key, required this.marked, required this.onTap, this.enabled = true});
  final bool marked;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: marked ? 'Marked for removal. Tap to unmark' : 'Not marked. Tap to mark for removal',
      child: Material(
        shape: const CircleBorder(),
        color: marked ? cs.error : Colors.black54,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Icon(
              marked ? Icons.delete : Icons.delete_outline,
              size: 20,
              color: marked ? cs.onError : (enabled ? Colors.white : Colors.white38),
            ),
          ),
        ),
      ),
    );
  }
}

class PhotoTile extends StatelessWidget {
  const PhotoTile({super.key, required this.state, required this.group, required this.id, required this.onOpen});
  final AppState state;
  final PhotoGroup group;
  final String id;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final f = state.features[id];
    final marked = state.selection.isMarked(id);
    final cs = Theme.of(context).colorScheme;
    return SizedBox(
      width: 128,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: marked ? cs.error : Colors.transparent, width: 3),
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(fit: StackFit.expand, children: [
                GestureDetector(onTap: onOpen, child: PhotoThumb(state: state, id: id)),
                if (marked) IgnorePointer(child: Container(color: cs.error.withValues(alpha: 0.25))),
                if (group.suggestedKeepId == id) const Positioned(left: 4, top: 4, child: SuggestedBadge()),
                if (f?.isVideo ?? false)
                  Positioned(
                    left: 4,
                    bottom: 4,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(8)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.play_arrow, size: 14, color: Colors.white),
                        Text(formatDuration(f!.durationSec),
                            style: const TextStyle(color: Colors.white, fontSize: 11)),
                      ]),
                    ),
                  ),
                if (f?.favorite ?? false)
                  const Positioned(
                      right: 4, top: 4, child: Icon(Icons.favorite, color: Colors.pinkAccent, size: 20)),
                Positioned(
                  right: 4,
                  bottom: 4,
                  child: MarkButton(
                    marked: marked,
                    enabled: marked || state.selection.canMark(group, id, state.features),
                    onTap: () => reportMark(context, state.toggleMark(group, id)),
                  ),
                ),
              ]),
            ),
          ),
          const SizedBox(height: 4),
          if (f != null) ...[
            Text(formatDate(f.created), style: Theme.of(context).textTheme.bodySmall, maxLines: 1),
            Text('${f.width}×${f.height} · ${formatBytes(f.fileSize)}',
                style: Theme.of(context).textTheme.bodySmall, maxLines: 1),
          ],
        ],
      ),
    );
  }
}
