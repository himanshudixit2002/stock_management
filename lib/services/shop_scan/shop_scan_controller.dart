import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:uuid/uuid.dart';

import '../../models/product_model.dart';
import '../../models/shop_scan_item.dart';
import 'frame_picker.dart';
import 'scan_merge.dart';
import 'shop_media.dart' as media;
import 'shop_scan_service.dart';
import 'shop_video.dart';

/// A photo on its way to being read.
class ScanPhoto {
  const ScanPhoto({
    required this.id,
    required this.bytes,
    required this.aspect,
  });

  final String id;
  final Uint8List bytes;

  /// Width over height.
  final double aspect;
}

enum PieceState { waiting, reading, done, failed }

/// A few photos, and what was said over them, read in one go.
class ScanPiece {
  ScanPiece({required this.photos, this.sound});

  final List<ScanPhoto> photos;
  Uint8List? sound;
  PieceState state = PieceState.waiting;
  String problem = '';

  /// Times it was told to come back later.
  int refusals = 0;

  /// Everything seen in these photos, for drawing over them.
  List<ShopScanItem> sightings = const [];
}

/// Runs a shop scan: photos and videos in, checked products out.
///
/// Reading happens in pieces, three at a time, so the first products can be
/// checked while the rest are still being read.
class ShopScanController extends ChangeNotifier {
  ShopScanController({
    ShopScanService? service,
    this.drafts = const ShopScanDraftStore(),
    this.companyId = '',
    this.context = const ShopContext(),
    Iterable<ProductModel> catalogue = const [],
    Future<ShopVideo> Function(XFile file)? openVideo,
    Future<Uint8List> Function(Uint8List bytes)? shrink,
    Future<Thumb?> Function(Uint8List bytes)? thumbOf,
    String Function()? newId,
    this.rest = const Duration(seconds: 12),
  }) : _service = service ?? ShopScanService(),
       _matcher = CatalogueMatcher(catalogue),
       _openVideo = openVideo ?? media.openShopVideo,
       _shrink = shrink ?? media.shrinkPhoto,
       _thumbOf = thumbOf ?? thumbOfPhoto,
       _newId = newId ?? const Uuid().v4;

  final ShopScanService _service;
  final ShopScanDraftStore drafts;
  final String companyId;
  final ShopContext context;
  CatalogueMatcher _matcher;
  final Future<ShopVideo> Function(XFile file) _openVideo;
  final Future<Uint8List> Function(Uint8List bytes) _shrink;
  final Future<Thumb?> Function(Uint8List bytes) _thumbOf;
  final String Function() _newId;

  /// How long to wait when told there are too many requests a minute.
  final Duration rest;
  Timer? _resting;

  /// Read at once. More would hit the service's own limit per minute.
  static const _atOnce = 3;
  static const maxPhotosPicked = 40;
  static const maxVideo = Duration(minutes: 3);
  static const _window = Duration(seconds: 12);
  static const _step = Duration(milliseconds: 900);
  static const _overlap = Duration(milliseconds: 1500);

  final List<ScanPiece> _pieces = [];
  List<ShopScanItem> _items = [];
  final List<ShopScanItem> _undo = [];
  final List<FrameLook> _seen = [];
  int _preparing = 0;
  int _reading = 0;
  bool _disposed = false;
  Timer? _saveSoon;

  List<ScanPiece> get pieces => List.unmodifiable(_pieces);
  List<ShopScanItem> get items => List.unmodifiable(_items);

  /// Taking pictures out of a video, or making photos smaller.
  bool get isPreparing => _preparing > 0;
  bool get isReading =>
      _pieces.any(
        (p) => p.state == PieceState.waiting || p.state == PieceState.reading,
      ) ||
      isPreparing;
  bool get hasFailures => _pieces.any((p) => p.state == PieceState.failed);

  /// Why the last thing failed: an error code from [ShopScanException].
  String failure = '';
  String failureMessage = '';

  int? photosLeft;
  int? monthlyPhotos;

  /// Of the last video: how many moments were looked at, and how many were
  /// too smeared or dark to use.
  int blurredMoments = 0;
  int videoMoments = 0;

  /// 0 to 1, across everything handed over so far.
  double get progress {
    if (_pieces.isEmpty) return 0;
    final done = _pieces
        .where(
          (p) => p.state == PieceState.done || p.state == PieceState.failed,
        )
        .length;
    // A video still being opened will add more pieces, so never full yet.
    return done / (_pieces.length + (isPreparing ? 1 : 0));
  }

  List<ShopScanItem> _with(ScanStatus status) => [
    for (final i in _items)
      if (i.status == status) i,
  ];
  List<ShopScanItem> get waiting => _with(ScanStatus.waiting);
  List<ShopScanItem> get confirmed => _with(ScanStatus.confirmed);
  List<ShopScanItem> get skipped => _with(ScanStatus.skipped);

  /// Everything known, nothing odd: fit to be checked at a glance.
  List<ShopScanItem> get ready => [
    for (final i in waiting)
      if (i.isComplete) i,
  ];

  ShopScanItem? item(String id) => _items.where((i) => i.id == id).firstOrNull;

  ScanPhoto? photo(String id) => id.isEmpty
      ? null
      : _pieces.expand((p) => p.photos).where((p) => p.id == id).firstOrNull;

  void _changed({bool save = false}) {
    if (_disposed) return;
    if (save) {
      _saveSoon?.cancel();
      _saveSoon = Timer(const Duration(milliseconds: 400), saveDraft);
    }
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Putting photos and videos in
  // ---------------------------------------------------------------------------

  Future<void> loadAllowance() async {
    final found = await _service.allowance();
    if (found == null || _disposed) return;
    photosLeft = found.left;
    monthlyPhotos = found.monthly;
    _changed();
  }

  /// Photos the owner chose. Returns how many were kept: the same shelf twice
  /// is read once.
  Future<int> addPhotos(List<Uint8List> photos) async {
    _preparing++;
    _changed();
    var kept = 0;
    try {
      for (final raw in photos.take(maxPhotosPicked)) {
        final bytes = await _shrink(raw);
        final thumb = await _thumbOf(bytes);
        if (_disposed) return kept;
        final look = thumb == null ? null : FrameLook.of(thumb);
        // Only a near copy: these were taken on purpose, one by one.
        if (look != null && _seen.any((s) => s.differenceFrom(look) < 3)) {
          continue;
        }
        if (look != null) _seen.add(look);
        kept++;
        _pieces.add(
          ScanPiece(
            photos: [
              ScanPhoto(
                id: _newId(),
                bytes: bytes,
                aspect: thumb == null || thumb.height == 0
                    ? 4 / 3
                    : thumb.width / thumb.height,
              ),
            ],
          ),
        );
        _pump();
        _changed();
      }
    } finally {
      _preparing--;
      _changed();
    }
    return kept;
  }

  /// A video, filmed here or chosen. Throws [ShopVideoException] when it
  /// cannot be opened.
  Future<void> addVideo(XFile file) async {
    _preparing++;
    _changed();
    ShopVideo? video;
    try {
      video = await _openVideo(file);
      blurredMoments = 0;
      videoMoments = 0;
      final end = video.length < maxVideo ? video.length : maxVideo;
      for (var from = Duration.zero; from < end; from += _window) {
        final to = from + _window < end ? from + _window : end;
        final piece = await _pieceOf(video, from, to, end);
        if (_disposed) return;
        if (piece != null) {
          _pieces.add(piece);
          _pump();
        }
        _changed();
      }
    } finally {
      await video?.dispose();
      _preparing--;
      _changed();
    }
  }

  /// The best pictures and the words of one stretch of video.
  Future<ScanPiece?> _pieceOf(
    ShopVideo video,
    Duration from,
    Duration to,
    Duration end,
  ) async {
    final moments = [for (var at = from + _step ~/ 2; at < to; at += _step) at];
    if (moments.isEmpty) moments.add(from + (to - from) ~/ 2);
    final thumbs = await video.thumbs(moments);
    final looks = [for (final t in thumbs) t == null ? null : FrameLook.of(t)];
    final sound = await video.sound(
      from > _overlap ? from - _overlap : Duration.zero,
      to + _overlap < end ? to + _overlap : end,
    );
    final picked = pickFrames(looks, already: _seen, keepOne: sound != null);
    videoMoments += moments.length;
    blurredMoments += _smeared(looks);

    final photos = <ScanPhoto>[];
    for (final i in picked) {
      final bytes = await video.photo(moments[i]);
      if (bytes == null) continue;
      _seen.add(looks[i]!);
      photos.add(
        ScanPhoto(
          id: _newId(),
          bytes: bytes,
          aspect: thumbs[i]!.width / thumbs[i]!.height,
        ),
      );
    }
    return photos.isEmpty && sound == null
        ? null
        : ScanPiece(photos: photos, sound: sound);
  }

  static int _smeared(List<FrameLook?> looks) {
    final found = looks.nonNulls.toList();
    if (found.isEmpty) return looks.length;
    final best = found.map((l) => l.sharpness).reduce(math.max);
    return found
        .where((l) => l.light < kTooDark || l.sharpness < best * 0.35)
        .length;
  }

  // ---------------------------------------------------------------------------
  // Reading
  // ---------------------------------------------------------------------------

  void _pump() {
    if (failure == 'monthly_limit') {
      // The rest would only be refused one by one.
      for (final p in _pieces) {
        if (p.state == PieceState.waiting) p.state = PieceState.failed;
      }
      return;
    }
    while (_reading < _atOnce && _resting == null) {
      final next = _pieces
          .where((p) => p.state == PieceState.waiting)
          .firstOrNull;
      if (next == null) return;
      next.state = PieceState.reading;
      _reading++;
      unawaited(_read(next));
    }
  }

  Future<void> _read(ScanPiece piece) async {
    try {
      final reading = await _service.read(
        photos: [for (final p in piece.photos) (id: p.id, bytes: p.bytes)],
        sound: piece.sound,
        context: context,
        newId: _newId,
      );
      if (_disposed) return;
      piece
        ..state = PieceState.done
        ..problem = reading.problem
        ..sightings = reading.items
        // Said once and read; there is no reason to hold on to a voice.
        ..sound = null;
      // Answers to requests in flight can arrive out of order; the smallest
      // number left is the latest.
      if (reading.photosLeft case final left?) {
        photosLeft = math.min(left, photosLeft ?? left);
      }
      monthlyPhotos = reading.monthlyPhotos ?? monthlyPhotos;
      _items = [
        for (final item in mergeSightings(_items, reading.items)) _placed(item),
      ];
    } on ShopScanException catch (e) {
      if (_disposed) return;
      if (e.code == 'rate_limited' && ++piece.refusals <= 4) {
        // A long video asks for a lot at once. It is not a failure, only a
        // queue, so the owner need not hear about it.
        piece.state = PieceState.waiting;
        _resting ??= Timer(rest, () {
          _resting = null;
          _pump();
        });
        return;
      }
      failure = e.code;
      failureMessage = e.message;
      piece.state = PieceState.failed;
      if (e.isLimit) photosLeft = 0;
    } finally {
      _reading--;
      if (!_disposed) {
        _pump();
        _changed(save: true);
      }
    }
  }

  /// [item] marked as the catalogue product it is, if it is one.
  ShopScanItem _placed(ShopScanItem item) {
    if (item.isExisting ||
        item.status != ScanStatus.waiting ||
        _notTheSame.contains(item.id)) {
      return item;
    }
    final match = _matcher.find(item);
    return match == null ? item : item.copyWith(existingId: match.id);
  }

  final Set<String> _notTheSame = {};

  /// What the shop already sells. Can arrive after the first products have.
  void setCatalogue(Iterable<ProductModel> catalogue) {
    _matcher = CatalogueMatcher(catalogue);
    _items = [for (final item in _items) _placed(item)];
    _changed();
  }

  void retryFailed() {
    failure = '';
    failureMessage = '';
    for (final p in _pieces) {
      if (p.state == PieceState.failed) p.state = PieceState.waiting;
    }
    _pump();
    _changed();
  }

  // ---------------------------------------------------------------------------
  // Checking
  // ---------------------------------------------------------------------------

  void _put(ShopScanItem next, {bool undoable = false}) {
    final at = _items.indexWhere((i) => i.id == next.id);
    if (at < 0) return;
    if (undoable) _undo.add(_items[at]);
    _items = [..._items]..[at] = next;
    _changed(save: true);
  }

  void setPrice(String id, double value) => _edit(
    id,
    (i) => i.copyWith(
      price: ScanValue(value, ScanSource.owner),
      priceChoices: const [],
    ),
  );

  void setStock(String id, int value) => _edit(
    id,
    (i) => i.copyWith(
      stock: ScanValue(value, ScanSource.owner),
      stockChoices: const [],
    ),
  );

  /// Prices it could be. One is said back for a yes; several are offered.
  void offerPrices(String id, List<double> prices) => _edit(
    id,
    (i) => i.copyWith(
      price: ScanValue(prices.first, ScanSource.said, sure: false),
      priceChoices: prices.length > 1 ? prices : const [],
    ),
  );

  void offerStocks(String id, List<int> counts) => _edit(
    id,
    (i) => i.copyWith(
      stock: ScanValue(counts.first, ScanSource.said, sure: false),
      stockChoices: counts.length > 1 ? counts : const [],
    ),
  );

  /// "No, not that": the question is open again.
  void forgetPrice(String id) => _edit(id, (i) => i.without(price: true));
  void forgetStock(String id) => _edit(id, (i) => i.without(stock: true));

  /// Puts a product at the end of the line, to be asked about last.
  void later(String id) {
    final found = item(id);
    if (found == null) return;
    _items = [
      for (final i in _items)
        if (i.id != id) i,
      found,
    ];
    _changed(save: true);
  }

  void setCost(String id, double value) =>
      _edit(id, (i) => i.copyWith(cost: ScanValue(value, ScanSource.owner)));

  void setName(String id, String name) {
    if (name.trim().isEmpty) return;
    _edit(id, (i) => i.copyWith(name: name.trim(), nameSure: true));
  }

  void setDetails(
    String id, {
    String? brand,
    String? size,
    String? category,
    String? unit,
  }) => _edit(
    id,
    (i) => i.copyWith(brand: brand, size: size, category: category, unit: unit),
  );

  void _edit(String id, ShopScanItem Function(ShopScanItem) change) {
    final found = item(id);
    if (found != null) _put(change(found));
  }

  /// The owner says this is not the catalogue product it was taken for.
  void isDifferentProduct(String id) {
    _notTheSame.add(id);
    _edit(id, (i) => i.copyWith(existingId: ''));
  }

  /// Lists the product. False while there is still something to ask.
  bool confirm(String id) {
    final found = item(id);
    if (found == null) return false;
    final open = found.isExisting
        ? found.asks.contains(ScanAsk.stock)
        : found.asks.isNotEmpty;
    if (open) return false;
    _put(found.copyWith(status: ScanStatus.confirmed), undoable: true);
    return true;
  }

  void skip(String id) {
    final found = item(id);
    if (found == null) return;
    _put(found.copyWith(status: ScanStatus.skipped), undoable: true);
  }

  /// Confirms products shown together. Any that are not complete are left.
  int confirmAll(Iterable<String> ids) {
    var done = 0;
    for (final id in ids.toList()) {
      if ((item(id)?.isComplete ?? false) && confirm(id)) done++;
    }
    return done;
  }

  bool get canUndo => _undo.isNotEmpty;

  /// Takes back the last yes or no, and returns the product it was about.
  String? undo() {
    if (_undo.isEmpty) return null;
    final before = _undo.removeLast();
    _put(before.copyWith(status: ScanStatus.waiting));
    return before.id;
  }

  /// Brings back everything that was skipped.
  void reviewSkipped() {
    _items = [
      for (final i in _items)
        i.status == ScanStatus.skipped
            ? i.copyWith(status: ScanStatus.waiting)
            : i,
    ];
    _changed(save: true);
  }

  // ---------------------------------------------------------------------------
  // Keeping and finishing
  // ---------------------------------------------------------------------------

  /// Everything still to do, from last time.
  void restore(List<ShopScanItem> saved) {
    _items = [..._items, for (final item in saved) _placed(item)];
    _changed();
  }

  /// A product that is now in the catalogue leaves the list for good.
  void saved(ShopScanItem item) {
    _undo.clear();
    _items = [
      for (final i in _items)
        if (i.id != item.id) i,
    ];
    // Straight away: this is what stops a second save from repeating it.
    unawaited(saveDraft());
    _changed();
  }

  Future<void> saveDraft() {
    _saveSoon?.cancel();
    return drafts.save(companyId, [
      for (final i in _items)
        if (i.status != ScanStatus.skipped) i,
    ]);
  }

  /// Forgets everything, ready for another shelf.
  Future<void> clear() {
    _pieces.clear();
    _items = [];
    _undo.clear();
    _seen.clear();
    _notTheSame.clear();
    failure = '';
    failureMessage = '';
    _changed();
    return saveDraft();
  }

  @override
  void dispose() {
    _disposed = true;
    if (_saveSoon?.isActive ?? false) unawaited(saveDraft());
    _saveSoon?.cancel();
    _resting?.cancel();
    _service.dispose();
    super.dispose();
  }
}
