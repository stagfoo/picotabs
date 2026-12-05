/// Smaller copies of animated pictures, for drawing on tiles.
///
/// The store keeps an animation byte for byte, because Android can decode one
/// but cannot encode one, and a re-encoded GIF comes back as a still. That
/// leaves a phone-camera GIF at full size, and Flutter decodes every frame of
/// it at full size: `cacheWidth` is ignored for animations (checked on this
/// engine: a 400px GIF asked for at 100 still decodes at 400, all frames). At
/// 1080px that is 4.6MB per frame per tile, redrawn at the GIF's own rate.
///
/// So each big animation gets one smaller animated GIF, made once in a
/// background isolate with a pure Dart codec and kept next to the store. A
/// tile draws the copy when there is one and the original until then. The
/// originals are never touched: the copy can always be made again, the
/// original cannot.
library;

import 'dart:io';
import 'dart:isolate';

import 'package:image/image.dart' as img;

/// The copy's shorter side, in pixels. A 2x2 tile on a 412dp-wide phone is
/// about 190dp, roughly 500px at the usual densities, so 512 stays sharp there
/// and is a quarter of the memory of a 1080px original per frame.
const smallSide = 512;

/// How much decoded image a shrink may hold at once. The codec decodes every
/// frame before resizing any, so a long full-size GIF could take hundreds of
/// MB in the background isolate; past this one is left at full size rather
/// than risk the launcher being killed for memory.
const _decodeBudget = 160 * 1024 * 1024;

class SmallAnimations {
  SmallAnimations();

  /// Media id to the path of its smaller copy, for those that have one.
  final Map<String, String> ready = {};

  final _tried = <String>{};
  Future<void>? _running;

  /// Where copies live: beside the store's `media` folder, not in it, so the
  /// store's own listing and reaping never see them.
  static Directory dirFor(String mediaPath) =>
      Directory('${File(mediaPath).parent.parent.path}/media-small');

  static String _copyPath(String mediaPath, String id) =>
      '${dirFor(mediaPath).path}/$id.$smallSide.gif';

  /// The path to draw for [id]: the copy when it exists, else the original.
  String pathFor(String id, String original) => ready[id] ?? original;

  /// Finds or makes copies for every animation in [media] (id to path), one at
  /// a time, calling [onReady] after each new one. Copies of media no longer
  /// stored are deleted.
  Future<void> prepare(
    Map<String, String> media,
    void Function() onReady,
  ) {
    return _running = (_running ?? Future.value()).then((_) async {
      if (media.isEmpty) return;
      final dir = dirFor(media.values.first);
      _sweep(dir, media.keys.toSet());

      for (final MapEntry(key: id, value: path) in media.entries) {
        if (ready.containsKey(id) || _tried.contains(id)) continue;
        _tried.add(id);
        final copy = _copyPath(path, id);
        if (File(copy).existsSync()) {
          ready[id] = copy;
          onReady();
          continue;
        }
        if (!isAnimated(path)) continue;
        // One file that fails to decode leaves just that picture at full
        // size; the rest still get their copies.
        if (await _shrinkInBackground(path, copy).catchError((Object _) => false)) {
          ready[id] = copy;
          onReady();
        }
      }
      // Only the folder listing and sweep can get here (each shrink has its
      // own catch above). Swallowed so one bad listing does not poison every
      // later call chained on [_running].
    }).catchError((Object _) {});
  }

  /// Drops [id]'s copy, for a picture replaced or removed under the same id:
  /// left alone, the old copy would go on being drawn in place of the new one.
  void forget(String id, String mediaPath) {
    ready.remove(id);
    _tried.remove(id);
    try {
      File(_copyPath(mediaPath, id)).deleteSync();
    } catch (_) {}
  }

  void _sweep(Directory dir, Set<String> keep) {
    if (!dir.existsSync()) return;
    for (final file in dir.listSync().whereType<File>()) {
      final name = file.uri.pathSegments.last;
      final id = name.split('.').first;
      // A leftover .tmp from a shrink that was killed half way goes too.
      if (!keep.contains(id) || name.endsWith('.tmp')) {
        try {
          file.deleteSync();
        } catch (_) {}
      }
    }
  }
}

/// A top-level function, not a method: a closure sent to an isolate carries
/// everything it can reach, and one made inside [SmallAnimations] reached the
/// pending Future it holds, which cannot be sent.
Future<bool> _shrinkInBackground(String path, String copy) =>
    Isolate.run(() => shrink(path, copy));

/// Whether the file at [path] is a GIF or an animated WebP, from its bytes.
bool isAnimated(String path) {
  try {
    final raf = File(path).openSync();
    final head = raf.readSync(32);
    raf.closeSync();
    return isAnimatedHeader(head);
  } catch (_) {
    return false;
  }
}

bool isAnimatedHeader(List<int> head) {
  String at(int start, int length) =>
      head.length < start + length
          ? ''
          : String.fromCharCodes(head.sublist(start, start + length));
  if (at(0, 6) == 'GIF87a' || at(0, 6) == 'GIF89a') return true;
  // RIFF....WEBPVP8X, with the animation bit (0x02) set in its flags byte.
  return at(0, 4) == 'RIFF' &&
      at(8, 4) == 'WEBP' &&
      at(12, 4) == 'VP8X' &&
      head.length > 20 &&
      head[20] & 0x02 != 0;
}

/// Writes a smaller animated GIF of [source] to [target]. False, and nothing
/// written, when it is not an animation, is already small, or is too big to
/// decode safely. Meant for a background isolate.
bool shrink(String source, String target) {
  final bytes = File(source).readAsBytesSync();
  final decoder = img.findDecoderForData(bytes);
  if (decoder == null) return false;
  final info = decoder.startDecode(bytes);
  if (info == null || decoder.numFrames() < 2) return false;

  final shorter = info.width < info.height ? info.width : info.height;
  if (shorter <= smallSide) return false;
  if (info.width * info.height * 4 * decoder.numFrames() > _decodeBudget) {
    return false;
  }

  final decoded = decoder.decode(bytes);
  if (decoded == null || decoded.numFrames < 2) return false;

  // To RGBA first. Resized straight from a GIF's palette frames, the encoder
  // writes a file whose second frame Flutter's decoder rejects ("Could not
  // getPixels for frame 1"); from RGBA every frame and its timing survive.
  final rgba = decoded.convert(numChannels: 4);
  // The shorter side to [smallSide], so a tile filled with BoxFit.cover is
  // never scaled up.
  final small = info.width < info.height
      ? img.copyResize(rgba, width: smallSide)
      : img.copyResize(rgba, height: smallSide);

  Directory(File(target).parent.path).createSync(recursive: true);
  // Written beside and renamed into place, so a shrink killed half way never
  // leaves a broken file where a finished one is expected.
  final temp = File('$target.tmp')..writeAsBytesSync(img.encodeGif(small));
  temp.renameSync(target);
  return true;
}
