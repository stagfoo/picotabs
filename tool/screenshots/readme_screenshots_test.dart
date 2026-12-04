import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picotabs/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'harness.dart';
import 'sample_apps.dart';

String app(String name) => 'com.sample.$name/com.sample.$name.Main';

void fakeLauncher() {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(const MethodChannel('picotabs/launcher'), (
        call,
      ) async {
        switch (call.method) {
          case 'listApps':
            return [
              for (final a in sampleApps)
                {
                  'packageName': a.packageName,
                  'activityName': '${a.packageName}.Main',
                  'label': a.label,
                },
            ];
          case 'appIcon':
            final pkg = (call.arguments as Map)['packageName'];
            return sampleApps.firstWhere((a) => a.packageName == pkg).icon;
          case 'isDefaultLauncher':
            return true;
          case 'mediaFiles':
            return <Object?, Object?>{};
          case 'listShortcuts':
          case 'takePendingShortcuts':
          case 'widgetProviders':
            return <Object?>[];
        }
        return null;
      });
  quietChannels(['picotabs/packages']);
}

Map<String, Object> tile(
  String name,
  int row,
  int col, [
  int w = 1,
  int h = 1,
]) => {
  'appId': app(name),
  'row': row,
  'col': col,
  if (w != 1) 'colSpan': w,
  if (h != 1) 'rowSpan': h,
};

void seedBoard() {
  final board = [
    {
      'id': 'tab-home',
      'name': 'Home',
      'tiles': [
        tile('camera', 0, 0, 2, 2),
        tile('chat', 0, 2),
        tile('mail', 0, 3),
        tile('calendar', 1, 2, 2),
        tile('music', 2, 0),
        tile('maps', 2, 1),
        tile('notes', 2, 3),
        tile('weather', 3, 0, 2),
        tile('clock', 3, 3),
      ],
    },
    {
      'id': 'tab-play',
      'name': 'Play',
      'tiles': [
        tile('games', 0, 0, 2, 2),
        tile('video', 0, 2),
        tile('podcasts', 0, 3),
        tile('reader', 1, 2, 2),
      ],
    },
    {
      'id': 'tab-work',
      'name': 'Work',
      'tiles': [tile('files', 0, 0), tile('translate', 0, 1)],
    },
    {'id': 'tab-all', 'name': 'All', 'tiles': <Object>[]},
  ];
  // ignore: invalid_use_of_visible_for_testing_member
  SharedPreferences.setMockInitialValues({
    'picotabs.board.v1': jsonEncode(board),
  });
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 15; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  await loadImages(tester);
}

void main() {
  setUpAll(loadFonts);

  testWidgets('tabs', (tester) async {
    phone(tester);
    fakeLauncher();
    seedBoard();
    await tester.pumpWidget(const PicoTabsApp());
    await settle(tester);
    await shoot(tester, 'home');

    await tester.tap(find.text('Play').first);
    await settle(tester);
    await shoot(tester, 'play');
    await finish(tester);
  });
}
