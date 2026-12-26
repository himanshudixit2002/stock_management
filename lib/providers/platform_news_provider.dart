import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/announcement_model.dart';
import '../models/company_plan_model.dart';
import '../models/feedback_model.dart';
import '../models/platform_config_model.dart';
import '../services/platform_news_service.dart';

/// What the platform says to this app: whether it is closed for repairs or too
/// old, how to reach support, the messages for the shop that is open, and the
/// answers to what somebody wrote.
///
/// Nothing here may ever stop somebody by accident. What cannot be read is as
/// if nobody had said anything.
class PlatformNewsProvider extends ChangeNotifier {
  PlatformNewsProvider({
    PlatformNewsService? service,
    Future<int> Function()? build,
  }) : _service = service ?? PlatformNewsService(),
       _build = build ?? _thisBuild;

  final PlatformNewsService _service;
  final Future<int> Function() _build;

  static const _readKey = 'platform_messages_read';
  static const _answersKey = 'platform_answers_seen';

  StreamSubscription<PlatformConfig>? _configSub;
  final List<StreamSubscription<Object?>> _shopSubs = [];

  PlatformConfig _config = const PlatformConfig();
  int _buildNumber = 0;
  String _companyId = '';
  List<Announcement> _forEverybody = const [];
  List<Announcement> _forThisShop = const [];
  Set<String> _read = const {};
  List<ShopFeedback> _letters = const [];
  int _answersSeen = 0;

  PlatformConfig get config => _config;

  bool _known = false;
  Timer? _patience;

  /// So long a page waits for the first answer.
  static const Duration patience = Duration(seconds: 4);

  /// Whether the platform has answered, or had its time to. Until then [config] is
  /// only what holds when nobody has said anything. A page for somebody new waits
  /// for this, or it would say one thing and a moment later another.
  bool get isKnown => _known;

  void _answered() {
    _patience?.cancel();
    _patience = null;
    _known = true;
  }

  /// Whether this app is older than the oldest that still works. Only Android:
  /// a web page brings its new version by itself.
  bool get isTooOld => _buildNumber > 0 && _buildNumber < _config.oldestBuild;

  static Future<int> _thisBuild() async {
    if (kIsWeb) return 0;
    final info = await PackageInfo.fromPlatform();
    return int.tryParse(info.buildNumber) ?? 0;
  }

  /// Starts listening to the settings of the platform. Also for somebody who is
  /// signed out: it says whether they may sign up. Can be called again.
  void start() {
    if (_configSub != null) return;
    if (!_known) {
      _patience ??= Timer(patience, () {
        _answered();
        notifyListeners();
      });
    }
    try {
      _configSub = _service.watchConfig().listen(
        (config) {
          _answered();
          _config = config;
          // What a shop can use is read all over the app without waiting for anything.
          PlanCatalog.freeForAll = config.freeForAll;
          PlanCatalog.offFeatures = config.offFeatures;
          PlanCatalog.aiOn = config.aiOn;
          notifyListeners();
        },
        onError: (Object _) {
          _configSub?.cancel();
          _configSub = null;
        },
      );
    } catch (_) {
      // Firebase is not ready. The next start asks again.
    }
    unawaited(_learn());
  }

  Future<void> _learn() async {
    try {
      _buildNumber = await _build();
      final prefs = await SharedPreferences.getInstance();
      _read = {...?prefs.getStringList(_readKey)};
      _answersSeen = prefs.getInt(_answersKey) ?? 0;
      notifyListeners();
    } catch (_) {}
  }

  /// Listens to the messages for [companyId], and to the answers to what [uid]
  /// wrote from there. Empty stops it.
  void openShop(String companyId, {String uid = ''}) {
    // Its line can have broken off since the app was opened.
    if (companyId.isNotEmpty) start();
    if (companyId == _companyId) return;
    _companyId = companyId;
    for (final sub in _shopSubs) {
      sub.cancel();
    }
    _shopSubs.clear();
    _forEverybody = const [];
    _forThisShop = const [];
    _letters = const [];
    if (companyId.isEmpty) return;
    try {
      _shopSubs
        ..add(
          _service.watchForEverybody().listen((all) {
            _forEverybody = all;
            notifyListeners();
          }, onError: (Object _) {}),
        )
        ..add(
          _service.watchFor(companyId).listen((all) {
            _forThisShop = all;
            notifyListeners();
          }, onError: (Object _) {}),
        );
      if (uid.isEmpty) return;
      _shopSubs.add(
        _service.watchLettersOf(uid, companyId).listen((all) {
          _letters = all;
          notifyListeners();
        }, onError: (Object _) {}),
      );
    } catch (_) {}
  }

  /// What this person wrote to the platform from this shop, the newest first.
  List<ShopFeedback> get letters => _letters;

  /// Answers they have not looked at yet.
  int get newAnswers => _letters
      .where(
        (l) =>
            l.isAnswered &&
            (l.repliedAt?.millisecondsSinceEpoch ?? 0) > _answersSeen,
      )
      .length;

  /// They have looked at the answers.
  Future<void> answersSeen() async {
    if (newAnswers == 0) return;
    _answersSeen = _letters.fold(
      _answersSeen,
      (last, l) => math.max(last, l.repliedAt?.millisecondsSinceEpoch ?? 0),
    );
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_answersKey, _answersSeen);
    } catch (_) {}
  }

  /// What is shown to somebody in this shop and was not put away yet, the
  /// newest first.
  List<Announcement> messagesFor({
    required String planId,
    required bool owner,
  }) {
    final found = [
      for (final message in [..._forThisShop, ..._forEverybody])
        if (!_read.contains(message.id) &&
            message.isFor(planId: planId, owner: owner))
          message,
    ];
    return found..sort(
      (a, b) =>
          (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0)),
    );
  }

  /// Puts a message away on this device.
  Future<void> putAway(Announcement message) async {
    _read = {..._read, message.id};
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      // Nobody gets a hundred of them. The oldest need not be remembered.
      final all = _read.toList();
      await prefs.setStringList(
        _readKey,
        all.sublist(all.length > 100 ? all.length - 100 : 0),
      );
    } catch (_) {}
  }

  @override
  void dispose() {
    _patience?.cancel();
    _configSub?.cancel();
    for (final sub in _shopSubs) {
      sub.cancel();
    }
    super.dispose();
  }
}
