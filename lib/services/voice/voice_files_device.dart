import 'dart:io';

import 'package:path_provider/path_provider.dart';

class VoiceFiles {
  late final Future<Directory> _folder = () async {
    final cache = await getApplicationCacheDirectory();
    return Directory('${cache.path}/nova_voice').create(recursive: true);
  }();

  Future<String?> read(String name) async {
    final file = File('${(await _folder).path}/$name');
    return await file.exists() ? file.readAsString() : null;
  }

  Future<void> write(String name, String text) async {
    final folder = (await _folder).path;
    // Another name first: half a file is worse than none.
    final file = await File('$folder/$name.part').writeAsString(text);
    await file.rename('$folder/$name');
  }

  Future<void> clear() async {
    await for (final file in (await _folder).list()) {
      await file.delete();
    }
  }
}
