import 'dart:js_interop';

import 'package:web/web.dart' as web;

class VoiceFiles {
  /// Not named like the app's own copy, which clears what it does not know.
  static const _cache = 'nova-voice';

  String _url(String name) => '/nova-voice/$name';

  Future<String?> read(String name) async {
    final cache = await web.window.caches.open(_cache).toDart;
    final found = await cache.match(_url(name).toJS).toDart;
    return found == null ? null : (await found.text().toDart).toDart;
  }

  Future<void> write(String name, String text) async {
    final cache = await web.window.caches.open(_cache).toDart;
    await cache.put(_url(name).toJS, web.Response(text.toJS)).toDart;
  }

  Future<void> clear() async {
    await web.window.caches.delete(_cache).toDart;
  }
}
