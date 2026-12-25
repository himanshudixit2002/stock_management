import 'dart:io';

import 'package:flutter/services.dart';

const _channel = MethodChannel('smartshelf/phone_book');

/// Whether this device can show its contacts. `PhoneBook.kt` is the other end.
bool get hasPhoneBook => Platform.isAndroid;

/// The name and number of whoever was chosen, or null when nobody was.
Future<({String name, String phone})?> pickFromPhoneBook() async {
  final person = await _channel.invokeMapMethod<String, String>('pick');
  return person == null
      ? null
      : (name: person['name'] ?? '', phone: person['phone'] ?? '');
}
