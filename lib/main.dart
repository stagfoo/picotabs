import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:stagfoo_design/stagfoo_design.dart';

import 'home_screen.dart';
import 'theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  runApp(const PicoTabsApp());
}

class PicoTabsApp extends StatelessWidget {
  const PicoTabsApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'picotabs',
      debugShowCheckedModeBanner: false,
      // Bloom by day, night by night: follows the phone's own setting.
      theme: SfTheme.bloom(),
      darkTheme: SfTheme.night(),
      builder: (context, child) {
        // Paper reads the mood from here, so every screen gets the one the
        // theme picked. Asking SfMood.of makes this rerun when it changes.
        Paper.mood = SfMood.of(context);
        return child!;
      },
      home: const HomeScreen(),
    );
  }
}
