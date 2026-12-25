import 'dart:js_interop';

@JS('navigator.contacts')
external _Contacts? get _contacts;

extension type _Contacts._(JSObject _) implements JSObject {
  external JSPromise<JSArray<_Person>> select(JSArray<JSString> wanted);
}

extension type _Person._(JSObject _) implements JSObject {
  external JSArray<JSString>? get name;
  external JSArray<JSString>? get tel;
}

/// Whether this browser can show the contacts of the phone. Chrome on Android
/// can, no browser on a computer does.
bool get hasPhoneBook => _contacts != null;

/// The name and number of whoever was chosen, or null when nobody was.
Future<({String name, String phone})?> pickFromPhoneBook() async {
  final contacts = _contacts;
  if (contacts == null) return null;
  final chosen = await contacts.select(['name'.toJS, 'tel'.toJS].toJS).toDart;
  final person = chosen.toDart.firstOrNull;
  if (person == null) return null;
  String first(JSArray<JSString>? all) =>
      all?.toDart.map((s) => s.toDart).firstOrNull ?? '';
  return (name: first(person.name), phone: first(person.tel));
}
