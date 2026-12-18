import 'package:flutter/material.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../app_state.dart';
import 'results_screen.dart';

class ScanningScreen extends StatefulWidget {
  const ScanningScreen({super.key, required this.state});
  final AppState state;

  @override
  State<ScanningScreen> createState() => _ScanningScreenState();
}

class _ScanningScreenState extends State<ScanningScreen> {
  String? error;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    WakelockPlus.enable();
    try {
      final ok = await widget.state.scan();
      if (!mounted) return;
      if (ok) {
        Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => ResultsScreen(state: widget.state)));
      } else {
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      WakelockPlus.disable();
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
            child: error != null
                ? Column(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.error_outline, size: 48),
                    const SizedBox(height: 12),
                    Text('Something went wrong while scanning.\n$error', textAlign: TextAlign.center),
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
                        if (s.total > 0) Text('${s.done} of ${s.total}'),
                        const SizedBox(height: 24),
                        const Text('Everything is happening on this phone. You can keep the app open; '
                            'the screen will stay on until the scan finishes.',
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
