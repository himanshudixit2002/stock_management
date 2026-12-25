import 'dart:async';
import 'dart:js_interop';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show VoidCallback;

import 'package:image_picker/image_picker.dart' show XFile;
import 'package:web/web.dart' as web;

import 'frame_picker.dart';
import 'shop_video.dart';

/// Browsers, through a hidden video element and a canvas.

const _soundRate = 16000;

Future<ShopVideo> openShopVideo(XFile file) async {
  final video = web.HTMLVideoElement()
    ..muted = true
    ..playsInline = true
    ..preload = 'auto'
    ..src = file.path;
  try {
    await _once(video, 'loadeddata', const Duration(seconds: 20));
    if (!video.duration.isFinite) {
      // A recording made in the browser does not know its own length until it
      // has been asked for a moment past its end.
      video.currentTime = 1e7;
      for (var i = 0; i < 50 && !video.duration.isFinite; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      video.currentTime = 0;
    }
    final seconds = video.duration;
    if (!seconds.isFinite || seconds <= 0 || video.videoWidth == 0) {
      throw const ShopVideoException('This video could not be opened.');
    }
    return _WebVideo(
      video,
      file.path,
      Duration(milliseconds: (seconds * 1000).round()),
    );
  } catch (_) {
    video.removeAttribute('src');
    throw const ShopVideoException('This video could not be opened.');
  }
}

/// A photo straight from a camera can be 10 MB; what is read from it fits in
/// a fraction of that. [side] is the longest it may be.
Future<Uint8List> shrinkPhoto(Uint8List bytes, {int side = kPhotoSide}) async {
  try {
    final bitmap = await web.window
        .createImageBitmap(web.Blob([bytes.toJS].toJS))
        .toDart;
    try {
      final longest = math.max(bitmap.width, bitmap.height);
      if (longest <= side && bytes.length < 700 * 1024) return bytes;
      final small = await _jpeg(bitmap, bitmap.width, bitmap.height, side);
      return small ?? bytes;
    } finally {
      bitmap.close();
    }
  } catch (_) {
    return bytes;
  }
}

/// Photos and videos dropped anywhere on the page. Returns how to stop.
VoidCallback listenForDrops({
  required void Function(bool over) onHover,
  required void Function(List<XFile> files) onFiles,
}) {
  var depth = 0;
  void enter(web.DragEvent event) {
    event.preventDefault();
    if (++depth == 1) onHover(true);
  }

  void over(web.DragEvent event) => event.preventDefault();
  void leave(web.DragEvent event) {
    if (--depth <= 0) {
      depth = 0;
      onHover(false);
    }
  }

  void drop(web.DragEvent event) {
    event.preventDefault();
    depth = 0;
    onHover(false);
    final files = event.dataTransfer?.files;
    if (files == null) return;
    final dropped = <XFile>[];
    for (var i = 0; i < files.length; i++) {
      final file = files.item(i);
      if (file == null) continue;
      dropped.add(
        XFile(
          web.URL.createObjectURL(file),
          name: file.name,
          mimeType: file.type,
          length: file.size,
        ),
      );
    }
    if (dropped.isNotEmpty) onFiles(dropped);
  }

  final handlers = <String, JSFunction>{
    'dragenter': enter.toJS,
    'dragover': over.toJS,
    'dragleave': leave.toJS,
    'drop': drop.toJS,
  };
  handlers.forEach((name, on) => web.document.addEventListener(name, on));
  return () => handlers.forEach(
    (name, on) => web.document.removeEventListener(name, on),
  );
}

/// Waits for [event], or fails after [limit] or on an error.
Future<void> _once(web.HTMLElement element, String event, Duration limit) {
  final done = Completer<void>();
  final ok = ((web.Event _) {
    if (!done.isCompleted) done.complete();
  }).toJS;
  final failed = ((web.Event _) {
    if (!done.isCompleted) done.completeError(StateError(event));
  }).toJS;
  element
    ..addEventListener(event, ok)
    ..addEventListener('error', failed);
  return done.future.timeout(limit).whenComplete(() {
    element
      ..removeEventListener(event, ok)
      ..removeEventListener('error', failed);
  });
}

(web.HTMLCanvasElement, web.CanvasRenderingContext2D) _canvas(int w, int h) {
  final canvas = web.HTMLCanvasElement()
    ..width = w
    ..height = h;
  return (canvas, canvas.getContext('2d')! as web.CanvasRenderingContext2D);
}

/// [source] as a JPEG no longer than [side].
Future<Uint8List?> _jpeg(
  web.CanvasImageSource source,
  int width,
  int height, [
  int side = kPhotoSide,
]) async {
  final scale = math.min(1, side / math.max(width, height));
  final (w, h) = ((width * scale).round(), (height * scale).round());
  final (canvas, context) = _canvas(w, h);
  context.drawImage(source, 0, 0, w, h);
  final made = Completer<web.Blob?>();
  canvas.toBlob(
    ((web.Blob? blob) => made.complete(blob)).toJS,
    'image/jpeg',
    kPhotoQuality.toJS,
  );
  final blob = await made.future;
  return blob == null
      ? null
      : (await blob.arrayBuffer().toDart).toDart.asUint8List();
}

class _WebVideo implements ShopVideo {
  _WebVideo(this._video, this._url, this.length);

  final web.HTMLVideoElement _video;
  final String _url;

  @override
  final Duration length;

  /// The whole recording as plain samples. Decoded once, when first needed.
  Future<Float32List?>? _samples;

  Future<bool> _seek(Duration moment) async {
    final seconds = moment.inMilliseconds / 1000;
    if ((_video.currentTime - seconds).abs() < 0.01 && _video.readyState >= 2) {
      return true;
    }
    final ready = _once(_video, 'seeked', const Duration(seconds: 5));
    _video.currentTime = seconds;
    try {
      await ready;
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<List<Thumb?>> thumbs(List<Duration> moments) async {
    const w = kThumbWidth;
    final h = math.max(9, w * _video.videoHeight ~/ _video.videoWidth);
    final (_, context) = _canvas(w, h);
    final found = <Thumb?>[];
    for (final moment in moments) {
      if (!await _seek(moment)) {
        found.add(null);
        continue;
      }
      context.drawImage(_video, 0, 0, w, h);
      final pixels = context.getImageData(0, 0, w, h).data.toDart;
      found.add(Thumb(Uint8List.fromList(pixels), w, h));
    }
    return found;
  }

  @override
  Future<Uint8List?> photo(Duration moment) async => await _seek(moment)
      ? _jpeg(_video, _video.videoWidth, _video.videoHeight)
      : null;

  @override
  Future<Uint8List?> sound(Duration from, Duration to) async {
    final samples = await (_samples ??= _decode());
    if (samples == null) return null;
    int at(Duration t) =>
        (t.inMilliseconds * _soundRate ~/ 1000).clamp(0, samples.length);
    return wavOf(
      Float32List.sublistView(samples, at(from), at(to)),
      _soundRate,
    );
  }

  Future<Float32List?> _decode() async {
    try {
      final reply = await web.window.fetch(_url.toJS).toDart;
      final data = await reply.arrayBuffer().toDart;
      // Decoding through a 16 kHz context resamples as it goes.
      final context = web.OfflineAudioContext(1.toJS, 1, _soundRate);
      final sound = await context.decodeAudioData(data).toDart;
      final first = sound.getChannelData(0).toDart;
      if (sound.numberOfChannels < 2) return first;
      final second = sound.getChannelData(1).toDart;
      return Float32List.fromList([
        for (var i = 0; i < first.length; i++) (first[i] + second[i]) / 2,
      ]);
    } catch (_) {
      // Filmed without a microphone, or in a format this browser cannot hear.
      return null;
    }
  }

  @override
  Future<void> dispose() async {
    _video
      ..pause()
      ..removeAttribute('src')
      ..load();
    _samples = null;
  }
}
