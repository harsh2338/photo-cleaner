import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/models.dart';
import '../core/sorting.dart';
import 'format.dart';
import 'photo_widgets.dart';
import 'review_screen.dart';
import 'viewer_screen.dart';

class ResultsScreen extends StatelessWidget {
  const ResultsScreen({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final kinds = GroupKind.values.where(state.scannedKinds.contains).toList();
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final marked = state.selection.marked.length;
        return DefaultTabController(
          length: kinds.length,
          child: Scaffold(
            appBar: AppBar(
              title: const Text('Results'),
              actions: [
                PopupMenuButton<SortMode>(
                  tooltip: 'Sort',
                  icon: const Icon(Icons.sort),
                  initialValue: state.sortMode,
                  onSelected: state.setSort,
                  itemBuilder: (_) => [
                    for (final m in SortMode.values)
                      CheckedPopupMenuItem(value: m, checked: m == state.sortMode, child: Text(m.label)),
                  ],
                ),
              ],
              bottom: TabBar(
                isScrollable: kinds.length > 2,
                tabs: [
                  for (final k in kinds) Tab(text: '${k.title} (${state.visibleGroups(k).length})'),
                ],
              ),
            ),
            body: Column(children: [
              if (state.scanning) _ScanBanner(state: state),
              if (!state.scanning && !state.scanFinished)
                MaterialBanner(
                  content: Text(state.scanError != null
                      ? 'The scan stopped because of an error: ${state.scanError}'
                      : 'The scan was stopped early, so these results cover only the newest '
                          '${plural(state.photosScanned, 'item')}. Scan again to check the rest '
                          '(already-checked items are remembered and go fast).'),
                  actions: const [SizedBox.shrink()],
                ),
              if (state.skippedNotOnDevice > 0)
                MaterialBanner(
                  content: Text('${plural(state.skippedNotOnDevice, 'photo')} stored only in iCloud were skipped, '
                      'so nothing had to be downloaded.'),
                  actions: const [SizedBox.shrink()],
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: Row(children: [
                  Expanded(
                    child: Text('Sorted by: ${state.sortMode.label}',
                        style: Theme.of(context).textTheme.bodySmall),
                  ),
                  if (state.hasVideoGroups || state.mediaFilter != MediaFilter.all)
                    for (final m in MediaFilter.values)
                      Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: ChoiceChip(
                          label: Text(m.label),
                          selected: state.mediaFilter == m,
                          onSelected: (_) => state.setFilter(m),
                        ),
                      ),
                ]),
              ),
              Expanded(
                child: TabBarView(children: [for (final k in kinds) _GroupList(state: state, kind: k)]),
              ),
            ]),
            bottomNavigationBar: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Row(children: [
                  Expanded(
                    child: Text(
                      marked == 0
                          ? 'Nothing marked yet'
                          : '${plural(marked, 'item')} marked · about ${formatBytes(state.markedBytes)}',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                  FilledButton(
                    onPressed: marked == 0
                        ? null
                        : () => Navigator.push(
                            context, MaterialPageRoute(builder: (_) => ReviewScreen(state: state))),
                    child: const Text('Review'),
                  ),
                ]),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _GroupList extends StatelessWidget {
  const _GroupList({required this.state, required this.kind});
  final AppState state;
  final GroupKind kind;

  @override
  Widget build(BuildContext context) {
    final groups = state.visibleGroups(kind);
    final kept = state.keptGroupCount(kind);
    final photos = groups.fold<int>(0, (s, g) => s + g.ids.length);
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: groups.length + 1,
      itemBuilder: (context, i) {
        if (i == 0) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                groups.isEmpty
                    ? 'No ${kind.title.toLowerCase()} found.'
                    : '${plural(groups.length, 'group')} · ${plural(photos, 'item')}',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 4),
              Text(
                kind == GroupKind.scene
                    ? 'These are different shots, not copies. ★ marks a suggestion only; '
                        'tap a photo to compare full screen.'
                    : '★ marks the photo we suggest keeping. Nothing is marked for removal until you tap 🗑.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (groups.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 4, children: [
                  FilledButton.tonalIcon(
                    icon: const Icon(Icons.auto_fix_high),
                    label: Text('Mark all except ★ in ${plural(groups.length, 'group')}'),
                    onPressed: () => _confirmMarkAll(context, groups),
                  ),
                  if (groups.any((g) => g.ids.any(state.selection.isMarked)))
                    TextButton(
                      onPressed: () => state.clearMarksIn(groups),
                      child: const Text('Clear all marks here'),
                    ),
                ]),
              ],
              if (kept > 0)
                TextButton(
                  onPressed: () => state.showKeptAgain(kind),
                  child: Text('Show ${plural(kept, 'group')} you chose to keep'),
                ),
            ]),
          );
        }
        return GroupCard(state: state, group: groups[i - 1]);
      },
    );
  }

  Future<void> _confirmMarkAll(BuildContext context, List<PhotoGroup> groups) async {
    final (n, bytes) = state.previewMarkAll(groups);
    if (n == 0) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Nothing to mark: the rest are ★, favourites or already marked.')));
      return;
    }
    final filter = state.mediaFilter == MediaFilter.all ? '' : ' (${state.mediaFilter.label.toLowerCase()} only)';
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Mark ${plural(n, 'item')}?'),
        content: Text(
          'This marks every item except the ★ one in the ${plural(groups.length, 'group')} on the '
          '${kind.title} tab$filter, about ${formatBytes(bytes)}. Favourites stay protected.\n\n'
          'Nothing is removed yet: you can unmark anything, and you will see the full list on the '
          'Review screen before your phone asks you to confirm.'
          '${state.scanning ? '\n\nGroups found later in this scan will not be marked.' : ''}',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text('Mark ${plural(n, 'item')}')),
        ],
      ),
    );
    if (ok == true) state.markAllButSuggestedIn(groups);
  }
}

class GroupCard extends StatelessWidget {
  const GroupCard({super.key, required this.state, required this.group});
  final AppState state;
  final PhotoGroup group;

  @override
  Widget build(BuildContext context) {
    final markedHere = group.ids.where(state.selection.isMarked).length;
    final ids = state.orderedGroupIds(group);
    final free = state.groupReclaimable(group);
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text(
                '${plural(group.ids.length, 'item')}'
                '${free > 0 ? ' · up to ${formatBytes(free)}' : ''}'
                '${markedHere > 0 ? ' · $markedHere marked' : ''}',
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            PopupMenuButton<String>(
              tooltip: 'Group actions',
              onSelected: (v) {
                switch (v) {
                  case 'all':
                    final n = state.markAllButSuggested(group);
                    if (n == 0) reportNothing(context);
                  case 'keep':
                    state.keepAll(group);
                  case 'clear':
                    state.clearGroup(group);
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'all', child: Text('Mark all except ★')),
                PopupMenuItem(value: 'clear', child: Text('Clear marks')),
                PopupMenuItem(value: 'keep', child: Text('Keep all (hide this group)')),
              ],
            ),
          ]),
          const SizedBox(height: 4),
          SizedBox(
            height: 175,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: ids.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, i) => PhotoTile(
                state: state,
                group: group,
                id: ids[i],
                onOpen: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => ViewerScreen(state: state, group: group, ids: ids, initial: i)),
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Wrap(spacing: 8, children: [
            ActionChip(
              avatar: const Icon(Icons.auto_fix_high, size: 18),
              label: const Text('Mark all except ★'),
              onPressed: () {
                final n = state.markAllButSuggested(group);
                if (n == 0) reportNothing(context);
              },
            ),
            ActionChip(
              avatar: const Icon(Icons.check_circle_outline, size: 18),
              label: const Text('Keep all'),
              onPressed: () => state.keepAll(group),
            ),
          ]),
        ]),
      ),
    );
  }

  void reportNothing(BuildContext context) {
    ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nothing to mark: the rest are favourites or already marked.')));
  }
}

/// Shown on top of the results while the scan is still running.
class _ScanBanner extends StatelessWidget {
  const _ScanBanner({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text(
                state.quietScan
                    ? 'Checking for new or deleted items since ${state.restoredFrom != null ? formatDate(state.restoredFrom!) : 'last time'}'
                        '${state.total > 0 ? ' (${state.done} of ${state.total})' : ''}. Your marks are kept.'
                    : state.total > 0
                        ? 'Still scanning: ${state.done} of ${state.total}. New groups appear here as they are found.'
                        : 'Still scanning…',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            TextButton(onPressed: state.cancelScan, child: const Text('Stop')),
          ]),
          LinearProgressIndicator(value: state.total > 0 ? state.done / state.total : null),
        ]),
      ),
    );
  }
}
