import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';

import '../app_state.dart';
import '../core/models.dart';
import 'format.dart';
import 'history_screen.dart';
import 'results_screen.dart';
import 'scanning_screen.dart';

class ScanOption {
  const ScanOption(this.kind, this.icon, this.title, this.description, this.speed);
  final GroupKind kind;
  final IconData icon;
  final String title;
  final String description;
  final String speed;
}

const scanOptions = [
  ScanOption(GroupKind.exact, Icons.copy_all_outlined, 'Exact copies',
      'The very same photo saved more than once.', 'Fastest · seconds'),
  ScanOption(GroupKind.near, Icons.burst_mode_outlined, 'Near copies',
      'Burst shots, re-downloads (e.g. WhatsApp), resized or re-saved versions.', 'A minute or two'),
  ScanOption(GroupKind.scene, Icons.landscape_outlined, 'Same scene',
      'Different shots of the same moment or place. Review these carefully, they are not true copies.',
      'Slowest · a few minutes'),
];

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final p = state.permission;
        return Scaffold(
          appBar: AppBar(
            title: const Text('Photo Cleaner'),
            actions: [
              IconButton(
                tooltip: 'History and help',
                icon: const Icon(Icons.history),
                onPressed: () => Navigator.push(
                    context, MaterialPageRoute(builder: (_) => HistoryScreen(state: state))),
              ),
            ],
          ),
          body: !state.ready
              ? const Center(child: CircularProgressIndicator())
              : (p == null || !p.hasAccess)
                  ? PermissionGate(state: state)
                  : _HomeBody(state: state),
        );
      },
    );
  }
}

class PermissionGate extends StatelessWidget {
  const PermissionGate({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final denied = state.permission == PermissionState.denied;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.photo_library_outlined, size: 72, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 16),
            Text('Let Photo Cleaner look at your photos',
                style: Theme.of(context).textTheme.titleLarge, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            const Text(
              'Your photos are analysed only on this phone. This app has no internet access, '
              'and nothing is ever uploaded.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              icon: const Icon(Icons.lock_open),
              label: const Text('Allow access'),
              onPressed: state.requestPermission,
            ),
            if (denied) ...[
              const SizedBox(height: 12),
              const Text('Access was turned off. You can turn it on in Settings.', textAlign: TextAlign.center),
              TextButton(onPressed: state.library.openSettings, child: const Text('Open Settings')),
            ],
          ],
        ),
      ),
    );
  }
}

class _HomeBody extends StatelessWidget {
  const _HomeBody({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final limited = state.permission == PermissionState.limited;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        Card(
          color: cs.secondaryContainer,
          child: const ListTile(
            leading: Icon(Icons.shield_outlined),
            title: Text('Private and safe'),
            subtitle: Text('Everything runs on this phone. Nothing is removed unless you choose it, '
                'and removed photos go to the trash where you can restore them for 30 days.'),
          ),
        ),
        if (limited)
          Card(
            color: cs.tertiaryContainer,
            child: ListTile(
              leading: const Icon(Icons.info_outline),
              title: const Text('Only some photos are shared with this app'),
              subtitle: const Text('Duplicates can only be found among the photos you allowed.'),
              trailing: TextButton(onPressed: state.library.openSettings, child: const Text('Change')),
            ),
          ),
        const SizedBox(height: 16),
        Text('What should I look for?', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        for (final o in scanOptions)
          Card(
            clipBehavior: Clip.antiAlias,
            child: CheckboxListTile(
              value: state.chosenKinds.contains(o.kind),
              onChanged: (_) => state.toggleKind(o.kind),
              secondary: Icon(o.icon, size: 32),
              title: Text(o.title),
              subtitle: Text('${o.description}\n${o.speed}'),
              isThreeLine: true,
            ),
          ),
        Card(
          clipBehavior: Clip.antiAlias,
          child: SwitchListTile(
            value: state.includeVideos,
            onChanged: state.setIncludeVideos,
            secondary: const Icon(Icons.videocam_outlined, size: 32),
            title: const Text('Include videos'),
            subtitle: const Text('Videos usually take the most space. They are matched with other videos '
                'of the same length (exact and near copies only).'),
            isThreeLine: true,
          ),
        ),
        const SizedBox(height: 16),
        // Results are always one tap away, also while a scan is running.
        if (state.hasResults && state.groups.isNotEmpty) ...[
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
            icon: const Icon(Icons.photo_library_outlined),
            label: Text('View results (${plural(state.groups.length, 'group')})'),
            onPressed: () =>
                Navigator.push(context, MaterialPageRoute(builder: (_) => ResultsScreen(state: state))),
          ),
          const SizedBox(height: 8),
        ],
        if (state.scanning)
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            icon: const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
            label: Text('${state.stage} ${state.progressText}'.trim()),
            onPressed: state.groups.isEmpty
                ? () => Navigator.push(context, MaterialPageRoute(builder: (_) => ScanningScreen(state: state)))
                : () => Navigator.push(context, MaterialPageRoute(builder: (_) => ResultsScreen(state: state))),
          )
        else
          (state.hasResults ? OutlinedButton.icon : FilledButton.icon)(
            style: (state.hasResults ? OutlinedButton.styleFrom : FilledButton.styleFrom)(
                minimumSize: const Size.fromHeight(56)),
            icon: const Icon(Icons.search),
            label: Text(state.hasResults ? 'Scan again (checks new and changed photos)' : 'Scan'),
            onPressed: state.chosenKinds.isEmpty
                ? null
                : () => Navigator.push(context, MaterialPageRoute(builder: (_) => ScanningScreen(state: state))),
          ),
        if (state.chosenKinds.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text('Tick at least one option above.', textAlign: TextAlign.center),
          ),
      ],
    );
  }
}
