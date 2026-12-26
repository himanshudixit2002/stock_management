import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Writes down on somebody's own record which app they use: the version, and
/// whether it is a phone or the web. So whoever runs the platform knows who
/// still has an old one, before it is switched off.
///
/// Once a day at most, and whenever the version is another. It must never be
/// the reason that anything else does not work.
abstract final class AppVisit {
  static const _key = 'app_visit';

  static Future<void> note(String uid, {FirebaseFirestore? firestore}) async {
    if (uid.isEmpty) return;
    try {
      final info = await PackageInfo.fromPlatform();
      final prefs = await SharedPreferences.getInstance();
      final now = DateTime.now();
      final said = '$uid ${info.version} ${now.year}-${now.month}-${now.day}';
      if (prefs.getString(_key) == said) return;
      await (firestore ?? FirebaseFirestore.instance)
          .collection('users')
          .doc(uid)
          .update({
            'app': {
              'version': info.version,
              'build': int.tryParse(info.buildNumber) ?? 0,
              'on': kIsWeb ? 'web' : defaultTargetPlatform.name.toLowerCase(),
              'at': FieldValue.serverTimestamp(),
            },
          });
      await prefs.setString(_key, said);
    } catch (e) {
      debugPrint('The visit was not written down: $e');
    }
  }
}
