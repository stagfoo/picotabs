import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:stagfoo_design/stagfoo_design.dart';

import 'home_screen.dart';
import 'look.dart';
import 'looks.dart';
import 'settings.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  // Before the first frame, so a chosen look does not flash bloom first.
  await Looks.instance.load();
  await Settings.instance.load();
  runApp(const PicoTabsApp());
}

class PicoTabsApp extends StatelessWidget {
  const PicoTabsApp({super.key});

  @override
  Widget build(BuildContext context) {
    final looks = Looks.instance;
    // Harmless when main already did it; tests pump the app without main.
    looks.load();
    Settings.instance.load();
    return ListenableBuilder(
      listenable: looks,
      builder: (context, _) {
        final chosen = looks.chosen;
        final theme = chosen?.toTheme();
        return MaterialApp(
          title: 'picotabs',
          debugShowCheckedModeBanner: false,
          // Auto: bloom by day, night by night, following the phone. A chosen
          // look is the same either way.
          theme: theme ?? SfTheme.bloom(),
          darkTheme: theme ?? SfTheme.night(),
          builder: (context, child) {
            // Paper reads the mood and look from here, so every screen gets
            // the one showing. Asking SfMood.of makes this rerun when it
            // changes.
            final mood = SfMood.of(context);
            Paper.mood = mood;
            Paper.look = chosen ??
                (mood.brightness == Brightness.dark ? Look.night : Look.bloom);
            return child!;
          },
          home: const HomeScreen(),
        );
      },
    );
  }
}
