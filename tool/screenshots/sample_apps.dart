// Made-up apps for launcher/inventory screenshots: tool/screenshots/catalog.tsv
// (package, label, emoji, colour, Android category) plus an icon per package
// in tool/screenshots/appicons/.
import 'dart:io';
import 'dart:typed_data';

class SampleApp {
  SampleApp(this.packageName, this.label, this.category);
  final String packageName;
  final String label;
  final int category;

  Uint8List get icon =>
      File('tool/screenshots/appicons/$packageName.png').readAsBytesSync();
}

final List<SampleApp> sampleApps = [
  for (final line in File('tool/screenshots/catalog.tsv').readAsLinesSync())
    if (line.trim().isNotEmpty)
      () {
        final f = line.split('\t');
        return SampleApp(f[0], f[1], int.parse(f[4]));
      }(),
];
