/// Where lines in Nova's voice are kept on this device: in the app's own cache
/// on a phone, in the browser's on the web.
library;

export 'voice_files_none.dart'
    if (dart.library.js_interop) 'voice_files_web.dart'
    if (dart.library.io) 'voice_files_device.dart';
