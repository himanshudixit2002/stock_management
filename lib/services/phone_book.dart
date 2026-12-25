/// Choosing one person from the contacts of the phone.
///
/// Android and Chrome hand over the one that was chosen and nothing else, so the
/// app asks for no right to read contacts.
library;

export 'phone_book_none.dart'
    if (dart.library.js_interop) 'phone_book_web.dart'
    if (dart.library.io) 'phone_book_device.dart';
