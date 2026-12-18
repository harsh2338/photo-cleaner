import 'package:flutter/material.dart';

import '../app_state.dart';
import 'results_screen.dart';

/// Shown only until the first duplicates are found; the scan then keeps going
/// in the background while the user reviews results.
class ScanningScreen extends StatefulWidget {
  const ScanningScreen({super.key, required this.state});
  final AppState state;

  @override
  State<ScanningScreen> createState() => _ScanningScreenState();
}

class _ScanningScreenState extends State<ScanningScreen> {
  bool _left = false;

  @override
  void initState() {
    super.initState();
    widget.state.addListener(_onChange);
    widget.state.startScan();
    // With results already on screen, go straight to them: the scan updates
    // them in place when it finishes.
    if (widget.state.groups.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _onChange());
    }
  }

  @override
  void dispose() {
    widget.state.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    if (_left || !mounted) return;
    final s = widget.state;
    if (s.scanError != null) {
      setState(() {});
      return;
    }
    final found = s.groups.isNotEmpty;
    if (found || s.scanFinished) {
      _left = true;
      Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => ResultsScreen(state: s)));
    } else if (!s.scanning) {
      _left = true; // cancelled
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) s.cancelScan();
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Scanning'), automaticallyImplyLeading: false),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: s.scanError != null
                ? Column(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.error_outline, size: 48),
                    const SizedBox(height: 12),
                    Text('Something went wrong while scanning.\n${s.scanError}', textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Back')),
                  ])
                : ListenableBuilder(
                    listenable: s,
                    builder: (context, _) => Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(s.stage, style: Theme.of(context).textTheme.titleMedium, textAlign: TextAlign.center),
                        const SizedBox(height: 24),
                        LinearProgressIndicator(value: s.total > 0 ? s.done / s.total : null, minHeight: 8),
                        const SizedBox(height: 12),
                        if (s.total > 0) Text(s.progressText),
                        const SizedBox(height: 24),
                        const Text(
                            'Starting with your newest photos. Results open as soon as the first '
                            'duplicates are found, and the scan carries on in the background.',
                            textAlign: TextAlign.center),
                        const SizedBox(height: 24),
                        OutlinedButton(onPressed: s.cancelScan, child: const Text('Cancel')),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
