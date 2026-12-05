import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:picotabs/small_animations.dart';

/// A [frames]-frame animated GIF, [w] x [h], each frame a different colour.
List<int> gif(int w, int h, {int frames = 3}) {
  final anim = img.Image(width: w, height: h, numChannels: 4);
  for (var i = 0; i < frames; i++) {
    final frame = i == 0 ? anim : img.Image(width: w, height: h, numChannels: 4);
    img.fill(frame, color: img.ColorRgba8(i * 80, 255 - i * 80, 90, 255));
    frame.frameDuration = 70;
    if (i > 0) anim.addFrame(frame);
  }
  return img.encodeGif(anim);
}

void main() {
  late Directory root;
  late Directory media;
  setUp(() {
    root = Directory.systemTemp.createTempSync('small');
    media = Directory('${root.path}/media')..createSync();
  });
  tearDown(() => root.deleteSync(recursive: true));

  String put(String id, List<int> bytes) =>
      (File('${media.path}/$id')..writeAsBytesSync(bytes)).path;

  test('a big GIF becomes a smaller one that still animates', () async {
    final path = put('m-1', gif(1000, 800, frames: 4));
    final copy = '${root.path}/media-small/m-1.512.gif';
    expect(shrink(path, copy), isTrue);

    // Read back through Flutter's own decoder, which is what draws it.
    final codec =
        await ui.instantiateImageCodec(File(copy).readAsBytesSync());
    expect(codec.frameCount, 4);
    for (var i = 0; i < 4; i++) {
      final frame = await codec.getNextFrame();
      // Shorter side to 512, so covering a tile never scales it up.
      expect((frame.image.width, frame.image.height), (640, 512));
      expect(frame.duration, const Duration(milliseconds: 70));
    }
    expect(File('$copy.tmp').existsSync(), isFalse);
  });

  test('leaves small animations and stills alone', () {
    final small = put('m-1', gif(300, 300));
    expect(shrink(small, '${root.path}/out.gif'), isFalse);

    final still = put('m-2', img.encodePng(img.Image(width: 900, height: 900)));
    expect(shrink(still, '${root.path}/out.gif'), isFalse);
    expect(File('${root.path}/out.gif').existsSync(), isFalse);
  });

  test('tells animations from stills by their bytes', () {
    expect(isAnimatedHeader('GIF89a....'.codeUnits), isTrue);
    expect(isAnimatedHeader('GIF87a....'.codeUnits), isTrue);
    final webp = [...'RIFF'.codeUnits, 0, 0, 0, 0, ...'WEBPVP8X'.codeUnits, 0, 0, 0, 0, 0x02];
    expect(isAnimatedHeader(webp), isTrue);
    webp[20] = 0x10; // extended, but only for alpha
    expect(isAnimatedHeader(webp), isFalse);
    expect(isAnimatedHeader(img.encodePng(img.Image(width: 2, height: 2))),
        isFalse);
  });

  test('prepare makes copies, reuses them, and sweeps orphans', () async {
    final big = put('m-1', gif(800, 800));
    final small = put('m-2', gif(100, 100));
    final orphan = File('${root.path}/media-small/gone.512.gif')
      ..createSync(recursive: true);

    var calls = 0;
    final cache = SmallAnimations();
    await cache.prepare({'m-1': big, 'm-2': small}, () => calls++);
    expect(cache.ready.keys, ['m-1']);
    expect(cache.pathFor('m-1', big), endsWith('media-small/m-1.512.gif'));
    expect(cache.pathFor('m-2', small), small);
    expect(orphan.existsSync(), isFalse);
    expect(calls, 1);

    // A fresh launch finds the copy on disk rather than making it again.
    final again = SmallAnimations();
    final made = File(cache.ready['m-1']!).lastModifiedSync();
    await again.prepare({'m-1': big}, () {});
    expect(again.ready['m-1'], cache.ready['m-1']);
    expect(File(again.ready['m-1']!).lastModifiedSync(), made);

    again.forget('m-1', big);
    expect(again.pathFor('m-1', big), big);
    expect(File(cache.ready['m-1']!).existsSync(), isFalse);
  });
}
