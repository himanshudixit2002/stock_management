import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart' show XFile;

import 'frame_picker.dart';
import 'shop_video.dart';

/// Android and iOS, through their own video decoders: `ShopMedia.kt` and the
/// `ShopMedia` class in `AppDelegate.swift`.
const _channel = MethodChannel('smartshelfkart/shop_media');

Future<ShopVideo> openShopVideo(XFile file) async {
  try {
    final ms = await _channel.invokeMethod<int>('length', {'path': file.path});
    if (ms != null && ms > 0) {
      return _DeviceVideo(file.path, Duration(milliseconds: ms));
    }
  } on PlatformException catch (_) {
    // Told below, in words that help.
  } on MissingPluginException catch (_) {}
  throw const ShopVideoException('This video could not be opened.');
}

/// The picker already hands over photos at the right size on a phone.
Future<Uint8List> shrinkPhoto(Uint8List bytes, {int side = kPhotoSide}) async =>
    bytes;

/// Files are not dropped onto a phone.
VoidCallback listenForDrops({
  required void Function(bool over) onHover,
  required void Function(List<XFile> files) onFiles,
}) => () {};

class _DeviceVideo implements ShopVideo {
  _DeviceVideo(this._path, this.length);

  final String _path;

  @override
  final Duration length;

  Future<T?> _call<T>(String method, Map<String, Object> arguments) async {
    try {
      return await _channel.invokeMethod<T>(method, {
        'path': _path,
        ...arguments,
      });
    } on PlatformException catch (_) {
      // One frame that will not decode is not worth losing the rest for.
      return null;
    }
  }

  @override
  Future<List<Thumb?>> thumbs(List<Duration> moments) async {
    final found = await _call<List<Object?>>('thumbs', {
      'at': [for (final m in moments) m.inMilliseconds],
      'width': kThumbWidth,
    });
    return [
      for (var i = 0; i < moments.length; i++)
        switch (found != null && i < found.length ? found[i] : null) {
          {
            'pixels': final Uint8List pixels,
            'width': final int width,
            'height': final int height,
          } =>
            Thumb(pixels, width, height),
          _ => null,
        },
    ];
  }

  @override
  Future<Uint8List?> photo(Duration moment) => _call<Uint8List>('photo', {
    'at': moment.inMilliseconds,
    'side': kPhotoSide,
    'quality': (kPhotoQuality * 100).round(),
  });

  @override
  Future<Uint8List?> sound(Duration from, Duration to) => _call<Uint8List>(
    'sound',
    {'from': from.inMilliseconds, 'to': to.inMilliseconds},
  );

  @override
  Future<void> dispose() async {}
}
