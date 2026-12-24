import 'package:flutter/foundation.dart';

/// What the app keeps in the browser so it opens without internet. Nothing to
/// do on a phone: the installed app is there anyway and Android keeps its data
/// for the app alone. See `web_device_web.dart`.
class WebDevice {
  const WebDevice._();

  static final ValueNotifier<bool> newVersionReady = ValueNotifier(false);
  static final ValueNotifier<bool> closeOtherTabs = ValueNotifier(false);

  static bool get holdsShopData => false;
  static Future<void> clearLeftovers(String? signedInUid) async {}
  static void signedIn(String uid) {}
  static Future<bool> siteAnswers() async => true;
  static Future<bool> hasUnsentChanges({required bool online}) async => false;
  static Future<void> forgetShopData({String? notice}) async {}
  static String? takeNotice() => null;
  static void useNewVersion() {}
}
