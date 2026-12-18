import 'dart:io';

import 'package:flutter/material.dart';

import '../app_state.dart';
import 'format.dart';
import 'photo_widgets.dart';

/// Final check before anything happens. Lists exactly what will be moved to
/// the trash; each photo can still be unmarked here.
class ReviewScreen extends StatefulWidget {
  const ReviewScreen({super.key, required this.state});
  final AppState state;

  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<ReviewScreen> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        final ids = s.selection.marked.toList();
        final n = ids.length;
        final cs = Theme.of(context).colorScheme;
        return Scaffold(
          appBar: AppBar(title: const Text('Review before removing')),
          body: CustomScrollView(slivers: [
            SliverToBoxAdapter(
              child: Card(
                margin: const EdgeInsets.all(12),
                color: cs.secondaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${plural(n, 'photo')} · about ${formatBytes(s.markedBytes)}',
                        style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 8),
                    Text(Platform.isIOS
                        ? 'These photos will be moved to Recently Deleted in the Photos app. '
                            'You can restore them from there for 30 days. If you use iCloud Photos, '
                            'they will also be removed from your other devices.'
                        : 'These photos will be moved to the phone\'s trash (Google Photos or Files → Trash). '
                            'You can restore them from there for 30 days.'),
                    const SizedBox(height: 8),
                    const Text('Your phone will ask you to confirm once more. Tap ✕ on a photo to keep it.'),
                  ]),
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              sliver: SliverGrid.builder(
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 130, mainAxisSpacing: 8, crossAxisSpacing: 8),
                itemCount: n,
                itemBuilder: (context, i) => ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Stack(fit: StackFit.expand, children: [
                    PhotoThumb(state: s, id: ids[i]),
                    Positioned(
                      right: 4,
                      top: 4,
                      child: Material(
                        color: Colors.black54,
                        shape: const CircleBorder(),
                        child: IconButton(
                          tooltip: 'Keep this photo',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.close, color: Colors.white, size: 18),
                          onPressed: () => s.unmark(ids[i]),
                        ),
                      ),
                    ),
                  ]),
                ),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 100)),
          ]),
          bottomNavigationBar: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(56), backgroundColor: cs.error, foregroundColor: cs.onError),
                icon: _busy
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.delete_outline),
                label: Text(n == 0 ? 'Nothing to move' : 'Move ${plural(n, 'photo')} to trash'),
                onPressed: (n == 0 || _busy) ? null : _confirm,
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _confirm() async {
    setState(() => _busy = true);
    try {
      final r = await widget.state.moveMarkedToTrash();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(r.moved > 0 ? 'Moved ${plural(r.moved, 'photo')} to trash' : 'Nothing was moved'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (r.moved > 0) Text('About ${formatBytes(r.bytes)} will be freed once the trash is emptied.'),
            if (r.notMoved > 0)
              Text('${plural(r.notMoved, 'photo')} stayed in your library (cancelled or not allowed). '
                  'They are still marked.'),
            if (r.dropped.isNotEmpty)
              Text('${plural(r.dropped.length, 'photo')} were left out: ${r.dropped.values.toSet().join('; ')}.'),
            const SizedBox(height: 8),
            const Text('You can restore moved photos from the trash for 30 days.'),
          ]),
          actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
        ),
      );
      if (mounted && widget.state.selection.marked.isEmpty) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Nothing was removed: $e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
