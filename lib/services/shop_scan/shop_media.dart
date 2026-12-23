/// Opening videos and shrinking photos, the way each platform does it.
library;

export 'shop_media_device.dart'
    if (dart.library.js_interop) 'shop_media_web.dart';
