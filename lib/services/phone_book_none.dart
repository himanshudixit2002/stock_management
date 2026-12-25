/// Whether this device can show its contacts.
bool get hasPhoneBook => false;

/// The name and number of whoever was chosen, or null when nobody was.
Future<({String name, String phone})?> pickFromPhoneBook() async => null;
