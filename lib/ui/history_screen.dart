import 'dart:io';

import 'package:flutter/material.dart';

import '../app_state.dart';
import 'format.dart';

class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final entries = state.ready ? state.history.entries : const [];
    return Scaffold(
      appBar: AppBar(title: const Text('History and help')),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('How your photos are protected', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              const Text('• Nothing is marked for removal unless you mark it.\n'
                  '• At least one photo in every group is always kept.\n'
                  '• Favourites can\'t be removed from this app.\n'
                  '• You review the full list before anything happens.\n'
                  '• Your phone asks you to confirm once more.\n'
                  '• Photos go to the trash, never straight to permanent deletion.\n'
                  '• This app has no internet access; everything stays on this phone.'),
              const SizedBox(height: 12),
              Text('Restoring a photo', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              Text(Platform.isIOS
                  ? 'Open Photos → Albums → Recently Deleted, select the photo and tap Recover. '
                      'Photos stay there for 30 days.'
                  : 'Open Google Photos → Collections → Trash (or your gallery app\'s Trash / Recycle bin), '
                      'select the photo and tap Restore. Photos stay there for 30 days.'),
            ]),
          ),
        ),
        const SizedBox(height: 8),
        Text('Moved to trash', style: Theme.of(context).textTheme.titleMedium),
        if (entries.isEmpty)
          const Padding(padding: EdgeInsets.all(16), child: Text('Nothing has been moved yet.')),
        for (final e in entries)
          ListTile(
            leading: const Icon(Icons.delete_outline),
            title: Text('${plural(e.ids.length, 'photo')} · ${formatBytes(e.bytes)}'),
            subtitle: Text(formatDate(e.time)),
          ),
      ]),
    );
  }
}
