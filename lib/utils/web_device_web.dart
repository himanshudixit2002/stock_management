import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;

/// What the app keeps in the browser so it opens without internet: its own
/// files (`web/app_worker.js`) and the shop's data (Firestore's store).
///
/// The rule for the data: it is there only while somebody is signed in. Shops
/// share computers, so it is wiped at every way out: the button, an expired
/// session, being removed by an admin, or signing out in another tab. A mark
/// says whose data the browser holds, so a wipe that was cut short is finished
/// at the next start, before the database opens.
class WebDevice {
  const WebDevice._();

  static const _ownerKey = 'smartshelf_data_of';
  static const _noticeKey = 'smartshelf_signed_out_notice';

  /// A newer release is on this computer and waits to be used.
  static final ValueNotifier<bool> newVersionReady = _listen(
    'smartshelf-new-version',
    already: web.window.has('smartshelfNewVersion'),
  );

  /// The newer release cannot start while another tab uses this one.
  static final ValueNotifier<bool> closeOtherTabs = _listen(
    'smartshelf-close-other-tabs',
  );

  static ValueNotifier<bool> _listen(String event, {bool already = false}) {
    final notifier = ValueNotifier(already);
    web.window.addEventListener(
      event,
      ((web.Event _) => notifier.value = true).toJS,
    );
    return notifier;
  }

  static String? get _owner {
    try {
      return web.window.localStorage.getItem(_ownerKey);
    } catch (_) {
      return null; // Storage is off in this browser, so nothing is kept.
    }
  }

  static bool get holdsShopData => _owner != null;

  /// Call before anything is read, once it is known who is signed in.
  static Future<void> clearLeftovers(String? signedInUid) async {
    final owner = _owner;
    if (owner == null || owner == signedInUid) return;
    await _wipe();
  }

  static String? _marked;

  /// Called on every build of the signed-in app, so it is free after the first.
  static void signedIn(String uid) {
    if (_marked == uid) return;
    _marked = uid;
    try {
      web.window.localStorage.setItem(_ownerKey, uid);
    } catch (_) {
      return;
    }
    web.window.dispatchEvent(web.Event('smartshelf-keep-app'));
  }

  /// Whether this site can be reached right now. The browser's own word for it
  /// only means there is a network, and a phone with signal and no internet has
  /// one of those.
  static Future<bool> siteAnswers() async {
    try {
      await web.window
          .fetch(
            '/app_worker.js?ping'.toJS,
            web.RequestInit(method: 'HEAD', cache: 'no-store'),
          )
          .toDart
          .timeout(const Duration(seconds: 3));
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Whether signing out now would lose something that was never sent. Gives a
  /// change that is on its way the time to arrive.
  static Future<bool> hasUnsentChanges({required bool online}) async {
    if (!holdsShopData) return false;
    try {
      await FirebaseFirestore.instance.waitForPendingWrites().timeout(
        Duration(seconds: online ? 12 : 5),
      );
      return false;
    } on TimeoutException {
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Wipes the shop's data and starts the page again: a database that was
  /// closed for wiping cannot be opened twice in one visit.
  static Future<void> forgetShopData({String? notice}) async {
    if (notice != null) {
      try {
        web.window.sessionStorage.setItem(_noticeKey, notice);
      } catch (_) {}
    }
    try {
      await FirebaseFirestore.instance.terminate().timeout(
        const Duration(seconds: 3),
      );
      await _wipe();
    } catch (e) {
      // The mark stays, so the next start wipes.
      debugPrint('Shop data not wiped yet: $e');
    }
    web.window.location.replace(web.window.location.pathname);
  }

  /// What to tell the person after [forgetShopData] started the page again.
  static String? takeNotice() {
    try {
      final notice = web.window.sessionStorage.getItem(_noticeKey);
      web.window.sessionStorage.removeItem(_noticeKey);
      return notice;
    } catch (_) {
      return null;
    }
  }

  static void useNewVersion() {
    closeOtherTabs.value = false;
    web.window.dispatchEvent(web.Event('smartshelf-use-new-version'));
  }

  static Future<void> _wipe() async {
    await FirebaseFirestore.instance.clearPersistence().timeout(
      const Duration(seconds: 4),
    );
    web.window.localStorage.removeItem(_ownerKey);
  }
}
