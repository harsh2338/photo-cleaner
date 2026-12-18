import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/models.dart';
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
              bottom: TabBar(
                isScrollable: kinds.length > 2,
                tabs: [
                  for (final k in kinds) Tab(text: '${k.title} (${state.visibleGroups(k).length})'),
                ],
              ),
            ),
            body: Column(children: [
              if (state.skippedNotOnDevice > 0)
                MaterialBanner(
                  content: Text('${plural(state.skippedNotOnDevice, 'photo')} stored only in iCloud were skipped, '
                      'so nothing had to be downloaded.'),
                  actions: const [SizedBox.shrink()],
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
                          : '${plural(marked, 'photo')} marked · about ${formatBytes(state.markedBytes)}',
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
                    : '${plural(groups.length, 'group')} · ${plural(photos, 'photo')}',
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
}

class GroupCard extends StatelessWidget {
  const GroupCard({super.key, required this.state, required this.group});
  final AppState state;
  final PhotoGroup group;

  @override
  Widget build(BuildContext context) {
    final markedHere = group.ids.where(state.selection.isMarked).length;
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text(
                '${plural(group.ids.length, 'photo')}${markedHere > 0 ? ' · $markedHere marked' : ''}',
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
              itemCount: group.ids.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, i) => PhotoTile(
                state: state,
                group: group,
                id: group.ids[i],
                onOpen: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => ViewerScreen(state: state, group: group, initial: i)),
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
