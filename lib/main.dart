import 'package:flutter/material.dart';

import 'app_state.dart';
import 'ui/home_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final state = AppState();
  state.init();
  runApp(PhotoCleanerApp(state: state));
}

class PhotoCleanerApp extends StatelessWidget {
  const PhotoCleanerApp({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    ThemeData theme(Brightness b) => ThemeData(
          colorSchemeSeed: const Color(0xFF00897B),
          brightness: b,
          useMaterial3: true,
        );
    return MaterialApp(
      title: 'Photo Cleaner',
      debugShowCheckedModeBanner: false,
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      home: HomeScreen(state: state),
    );
  }
}
