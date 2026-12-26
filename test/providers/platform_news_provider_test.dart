import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/models/announcement_model.dart';
import 'package:stock_management/models/platform_config_model.dart';
import 'package:stock_management/providers/platform_news_provider.dart';
import 'package:stock_management/services/platform_news_service.dart';

void main() {
  late FakeFirebaseFirestore db;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    db = FakeFirebaseFirestore();
  });

  PlatformNewsProvider news({int build = 0}) => PlatformNewsProvider(
    service: PlatformNewsService(firestore: db),
    build: () async => build,
  );

  Future<void> config(Map<String, Object?> says) =>
      db.collection('publicConfig').doc(PlatformConfig.docId).set(says);

  test('a platform that says nothing leaves all as it was', () async {
    final provider = news(build: 1)..start();
    await pumpEventQueue();
    expect(provider.isTooOld, isFalse);
    expect(provider.config.signupsOpen, isTrue);
    expect(provider.config.paused, isFalse);
    expect(provider.config.supportEmail, PlatformConfig.usualEmail);
    provider.dispose();
  });

  test('an app that is too old, and the web that never is', () async {
    await config({
      'app': {'oldestBuild': 53},
    });
    for (final (build, old) in [(52, true), (53, false), (0, false)]) {
      final provider = news(build: build)..start();
      await pumpEventQueue();
      expect(provider.isTooOld, old, reason: '$build');
      provider.dispose();
    }
  });

  test('a break is seen while the app is open, and its end too', () async {
    final provider = news()..start();
    await pumpEventQueue();
    await config({
      'pause': {'on': true, 'note': 'Back at 6'},
    });
    await pumpEventQueue();
    expect(provider.config.paused, isTrue);
    expect(provider.config.pauseNote, 'Back at 6');
    await config({
      'pause': {'on': false},
    });
    await pumpEventQueue();
    expect(provider.config.paused, isFalse);
    provider.dispose();
  });

  group('messages', () {
    Future<void> say(String id, Announcement message) =>
        db.collection('announcements').doc(id).set(message.toMap());

    setUp(() async {
      final day = DateTime(2026, 12);
      await say('all', Announcement(id: '', title: 'For all', createdAt: day));
      await say(
        'starter',
        Announcement(
          id: '',
          title: 'For Starter',
          planIds: const {'starter'},
          createdAt: day.add(const Duration(days: 1)),
        ),
      );
      await say(
        'owners',
        Announcement(
          id: '',
          title: 'For owners',
          ownersOnly: true,
          createdAt: day.add(const Duration(days: 2)),
        ),
      );
      await say(
        'c1',
        Announcement(
          id: '',
          title: 'For c1',
          everyone: false,
          companyId: 'c1',
          createdAt: day.add(const Duration(days: 3)),
        ),
      );
      await say(
        'over',
        Announcement(id: '', title: 'Over', until: day, createdAt: day),
      );
      await say(
        'back',
        Announcement(id: '', title: 'Taken back', live: false, createdAt: day),
      );
    });

    List<String> titles(
      PlatformNewsProvider provider, {
      String planId = 'max',
      bool owner = false,
    }) => [
      for (final m in provider.messagesFor(planId: planId, owner: owner))
        m.title,
    ];

    test('each shop sees what is meant for it, the newest first', () async {
      final provider = news()
        ..start()
        ..openShop('c1');
      await pumpEventQueue();
      expect(titles(provider), ['For c1', 'For all']);
      expect(titles(provider, planId: 'starter', owner: true), [
        'For c1',
        'For owners',
        'For Starter',
        'For all',
      ]);

      provider.openShop('c2');
      await pumpEventQueue();
      expect(titles(provider), ['For all']);
      provider.openShop('');
      expect(titles(provider), isEmpty);
      provider.dispose();
    });

    test('one that was put away stays away, also after a restart', () async {
      final provider = news()
        ..start()
        ..openShop('c1');
      await pumpEventQueue();
      await provider.putAway(
        provider.messagesFor(planId: 'max', owner: false).first,
      );
      expect(titles(provider), ['For all']);
      provider.dispose();

      final again = news()
        ..start()
        ..openShop('c1');
      await pumpEventQueue();
      expect(titles(again), ['For all']);
      again.dispose();
    });
  });

  group('answers', () {
    Future<void> letter(String id, String uid, {int? repliedAt}) => db
        .collection('companies')
        .doc('c1')
        .collection('feedback')
        .doc(id)
        .set({
          'userId': uid,
          'message': id,
          'createdAt': Timestamp.fromMillisecondsSinceEpoch(1000),
          if (repliedAt != null) ...{
            'state': 'done',
            'reply': 'Yes',
            'repliedAt': Timestamp.fromMillisecondsSinceEpoch(repliedAt),
          },
        });

    test('only ones own, and new until they were looked at', () async {
      await letter('mine', 'u1', repliedAt: 5000);
      await letter('waiting', 'u1');
      await letter('of somebody else', 'u2', repliedAt: 6000);
      final provider = news()
        ..start()
        ..openShop('c1', uid: 'u1');
      await pumpEventQueue();
      expect([for (final l in provider.letters) l.message], hasLength(2));
      expect(provider.newAnswers, 1);

      await provider.answersSeen();
      expect(provider.newAnswers, 0);
      expect(provider.letters, hasLength(2));

      // Another answer is new again.
      await letter('waiting', 'u1', repliedAt: 9000);
      await pumpEventQueue();
      expect(provider.newAnswers, 1);
      provider.dispose();

      final again = news()
        ..start()
        ..openShop('c1', uid: 'u1');
      await pumpEventQueue();
      expect(again.newAnswers, 1);
      again.dispose();
    });

    test('nobody gets the letters of whom they look over', () async {
      await letter('mine', 'u1', repliedAt: 5000);
      final provider = news()
        ..start()
        ..openShop('c1');
      await pumpEventQueue();
      expect(provider.letters, isEmpty);
      provider.dispose();
    });
  });
}
