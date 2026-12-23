import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/shop_scan_item.dart';
import 'package:stock_management/services/shop_scan/frame_picker.dart';
import 'package:stock_management/services/shop_scan/shop_scan_controller.dart';
import 'package:stock_management/services/shop_scan/shop_scan_service.dart';
import 'package:stock_management/services/shop_scan/shop_video.dart';

import 'frame_picker_test.dart' show shelf, smeared;

Map<String, Object?> found(
  String name, {
  double? mrp,
  double? price,
  int? quantity,
  String size = '',
  int photo = 0,
}) => {
  'photo': photo,
  'box': [0.1, 0.1, 0.4, 0.5],
  'name': name,
  'name_clear': true,
  'size': size,
  'unit': 'pcs',
  'mrp': mrp,
  'price': price,
  'price_sure': price != null,
  'quantity': quantity,
  'quantity_sure': quantity != null,
};

http.Response ok(List<Map<String, Object?>> items, {int left = 290}) =>
    http.Response(
      jsonEncode({'items': items, 'photos_left': left, 'monthly_photos': 300}),
      200,
    );

http.Response refused(int status, String code) => http.Response(
  jsonEncode({
    'detail': {'error': code, 'message': 'Told in words.'},
  }),
  status,
);

class _Video implements ShopVideo {
  _Video(this.frames, {this.talk = true});

  /// One view per second of video.
  final List<Thumb> frames;
  final bool talk;
  final photos = <Duration>[];
  bool disposed = false;

  @override
  Duration get length => Duration(seconds: frames.length);

  @override
  Future<List<Thumb?>> thumbs(List<Duration> moments) async => [
    for (final m in moments) frames[m.inSeconds.clamp(0, frames.length - 1)],
  ];

  @override
  Future<Uint8List?> photo(Duration moment) async {
    photos.add(moment);
    return Uint8List.fromList([1, moment.inSeconds]);
  }

  @override
  Future<Uint8List?> sound(Duration from, Duration to) async =>
      talk ? Uint8List.fromList([9]) : null;

  @override
  Future<void> dispose() async => disposed = true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<Map<String, dynamic>> asked;
  var id = 0;

  ShopScanController make(
    FutureOr<http.Response> Function(int call) answer, {
    List<ProductModel> catalogue = const [],
    ShopVideo? video,
  }) {
    asked = [];
    final controller = ShopScanController(
      companyId: 'c1',
      catalogue: catalogue,
      service: ShopScanService(
        headers: () async => {},
        client: MockClient((request) async {
          asked.add(jsonDecode(request.body) as Map<String, dynamic>);
          return answer(asked.length);
        }),
      ),
      openVideo: (_) async =>
          video ?? (throw const ShopVideoException('no video')),
      shrink: (bytes) async => bytes,
      // The first byte says which shelf a photo is of.
      thumbOf: (bytes) async => shelf(bytes.first),
      newId: () => 'id${id++}',
      rest: const Duration(milliseconds: 5),
    );
    addTearDown(controller.dispose);
    return controller;
  }

  Uint8List photo(int shelf) => Uint8List.fromList([shelf]);
  Future<void> settle(ShopScanController c) async {
    for (var i = 0; i < 100 && c.isReading; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }
  }

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('photos become products to check', () async {
    final c = make((_) => ok([found('Parle-G', mrp: 10)]));
    expect(await c.addPhotos([photo(1)]), 1);
    await settle(c);
    expect(c.waiting.single.name, 'Parle-G');
    expect(c.photo(c.waiting.single.photoId), isNotNull);
    expect((c.photosLeft, c.monthlyPhotos, c.progress), (290, 300, 1));
  });

  test('Hindi survives a reply that does not say how it is written', () async {
    final c = make(
      (_) => http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'items': [
              {...found('Parle-G'), 'said': 'दस रुपये'},
            ],
          }),
        ),
        200,
      ),
    );
    await c.addPhotos([photo(1)]);
    await settle(c);
    expect(c.waiting.single.said, 'दस रुपये');
  });

  test('the same photo twice is read once', () async {
    final c = make((_) => ok([]));
    expect(await c.addPhotos([photo(1), photo(1), photo(2)]), 2);
    await settle(c);
    expect(asked, hasLength(2));
  });

  test('at most three are read at once', () async {
    final gate = Completer<void>();
    var open = 0, most = 0;
    final c = make((_) async {
      most = most > ++open ? most : open;
      await gate.future;
      open--;
      return ok([]);
    });
    await c.addPhotos([for (var i = 0; i < 8; i++) photo(i)]);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect((most, asked.length), (3, 3));
    gate.complete();
    await settle(c);
    expect((most, asked.length), (3, 8));
  });

  test('a video gives a few sharp pictures and its words', () async {
    final video = _Video([
      for (var s = 0; s < 20; s++)
        s.isEven ? shelf(s ~/ 4) : smeared(shelf(s ~/ 4), 9),
    ]);
    final c = make((_) => ok([]), video: video);
    await c.addVideo(XFile('walk.mp4'));
    await settle(c);
    // Two stretches of twelve seconds; five shelves between them.
    expect(asked, hasLength(2));
    expect(video.photos, hasLength(5));
    expect(video.photos.every((m) => m.inSeconds.isEven), isTrue);
    expect(asked.every((a) => a['audio'] != null), isTrue);
    expect(video.disposed, isTrue);
    expect(c.blurredMoments, greaterThan(5));
  });

  test('a silent video sends no sound', () async {
    final c = make((_) => ok([]), video: _Video([shelf(1)], talk: false));
    await c.addVideo(XFile('walk.mp4'));
    await settle(c);
    expect(asked.single.containsKey('audio'), isFalse);
  });

  test('a file that is not a video says so and leaves nothing busy', () async {
    final c = make((_) => ok([]));
    await expectLater(
      c.addVideo(XFile('notes.txt')),
      throwsA(isA<ShopVideoException>()),
    );
    expect(c.isReading, isFalse);
  });

  test('a failed photo can be tried again', () async {
    final c = make(
      (call) => call == 1
          ? refused(503, 'model_unavailable')
          : ok([found('Parle-G', mrp: 10)]),
    );
    await c.addPhotos([photo(1)]);
    await settle(c);
    expect((c.hasFailures, c.failureMessage), (true, 'Told in words.'));
    c.retryFailed();
    await settle(c);
    expect((c.hasFailures, c.waiting.length), (false, 1));
  });

  test('too many a minute is waited out, not reported', () async {
    final c = make(
      (call) => call <= 2
          ? refused(429, 'rate_limited')
          : ok([found('Parle-G', mrp: 10)]),
    );
    await c.addPhotos([photo(1), photo(2)]);
    await settle(c);
    expect((c.hasFailures, c.failure, c.waiting.length), (false, '', 1));
    expect(asked, hasLength(4));
  });

  test('but not for ever', () async {
    final c = make((_) => refused(429, 'rate_limited'));
    await c.addPhotos([photo(1)]);
    await settle(c);
    expect((c.hasFailures, asked.length), (true, 5));
  });

  test('when the month is used up the rest are not even sent', () async {
    final c = make((_) => refused(429, 'monthly_limit'));
    await c.addPhotos([for (var i = 0; i < 9; i++) photo(i)]);
    await settle(c);
    expect(asked.length, lessThanOrEqualTo(4));
    expect((c.photosLeft, c.failure), (0, 'monthly_limit'));
  });

  test('waiting for a sign-in that never comes is given up', () {
    fakeAsync((async) {
      final service = ShopScanService(
        headers: () => Completer<Map<String, String>>().future,
        client: MockClient((_) async => ok([])),
      );
      Object? failure;
      service
          .read(photos: [(id: 'p', bytes: photo(1))], newId: () => 'x')
          .then<void>((_) {}, onError: (Object e) => failure = e);
      ({int left, int monthly})? left = (left: 1, monthly: 1);
      service.allowance().then((v) => left = v);
      async.elapse(const Duration(seconds: 20));
      expect((failure! as ShopScanException).code, 'timeout');
      expect(left, isNull);
    });
  });

  group('checking', () {
    Future<ShopScanController> scanned(
      List<Map<String, Object?>> items, {
      List<ProductModel> catalogue = const [],
    }) async {
      final c = make((_) => ok(items), catalogue: catalogue);
      await c.addPhotos([photo(1)]);
      await settle(c);
      return c;
    }

    test('nothing is listed while something is still to be asked', () async {
      final c = await scanned([found('Parle-G', mrp: 10)]);
      final id = c.waiting.single.id;
      expect(c.item(id)!.asks, [ScanAsk.stock]);
      expect(c.confirm(id), isFalse);
      c.setStock(id, 24);
      expect(c.confirm(id), isTrue);
      expect(c.confirmed.single.stock!.source, ScanSource.owner);
    });

    test('several at once, but only the complete ones', () async {
      final c = await scanned([
        found('Parle-G', price: 10, quantity: 24),
        found('Maggi', price: 14),
        found('Lux', mrp: 38, price: 40, quantity: 3),
      ]);
      expect(c.ready.map((i) => i.name), ['Parle-G']);
      expect(c.confirmAll([for (final i in c.items) i.id]), 1);
      expect(c.waiting.map((i) => i.name), ['Maggi', 'Lux']);
    });

    test('a yes or no can be taken back', () async {
      final c = await scanned([
        found('Parle-G', price: 10, quantity: 24),
        found('Maggi', price: 14, quantity: 2),
      ]);
      final [a, b] = [for (final i in c.items) i.id];
      c
        ..confirm(a)
        ..skip(b);
      expect(c.undo(), b);
      expect(c.undo(), a);
      expect((c.waiting.length, c.undo()), (2, null));
    });

    test('a product already listed is offered as stock to add', () async {
      final known = ProductModel(
        id: 'p1',
        name: 'Parle-G',
        categoryId: 'x',
        quantity: 5,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      final c = await scanned([found('Parle-G', mrp: 10)], catalogue: [known]);
      final id = c.waiting.single.id;
      expect(c.item(id)!.existingId, 'p1');
      expect(c.ready, isEmpty);
      c.isDifferentProduct(id);
      expect(c.item(id)!.isExisting, isFalse);
    });
  });

  group('unfinished work', () {
    test('is there next time, minus what was saved or refused', () async {
      final c = make(
        (_) => ok([
          found('Parle-G', price: 10, quantity: 24),
          found('Maggi', price: 14),
          found('Poster'),
        ]),
      );
      await c.addPhotos([photo(1)]);
      await settle(c);
      final [a, _, poster] = c.items;
      c
        ..confirm(a.id)
        ..skip(poster.id);
      await c.saveDraft();
      const store = ShopScanDraftStore();
      expect((await store.load('c1')).map((i) => i.name), ['Parle-G', 'Maggi']);
      expect(await store.load('other'), isEmpty);

      c.saved(a);
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect((await store.load('c1')).map((i) => i.name), ['Maggi']);
      await c.clear();
      expect(await store.load('c1'), isEmpty);
    });

    test('a damaged draft is ignored', () async {
      SharedPreferences.setMockInitialValues({
        'shop_scan_draft_c1': '{"items":[{"id":1},"x"',
      });
      expect(await const ShopScanDraftStore().load('c1'), isEmpty);
    });
  });

  test('silence is not sent as sound', () {
    expect(wavOf(Float32List(16000), 16000), isNull);
    final loud = Float32List.fromList([
      for (var i = 0; i < 1600; i++) i.isEven ? 0.4 : -0.4,
    ]);
    final wav = wavOf(loud, 16000)!;
    expect(ascii.decode(wav.sublist(0, 4)), 'RIFF');
    expect(wav.length, 44 + 3200);
  });
}
