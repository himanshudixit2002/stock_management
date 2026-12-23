import 'dart:async';

import 'package:flutter/foundation.dart' show Uint8List, kIsWeb;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../config/app_navigation.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/shop_scan_words.dart';
import '../../config/shop_type_presets.dart';
import '../../config/theme.dart';
import '../../models/product_model.dart';
import '../../models/shop_scan_item.dart';
import '../../providers/auth_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/category_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/stock_provider.dart';
import '../../services/nova_voice_service.dart';
import '../../services/shop_scan/shop_media.dart' as media;
import '../../services/shop_scan/shop_scan_controller.dart';
import '../../services/shop_scan/shop_scan_saver.dart';
import '../../services/shop_scan/shop_scan_service.dart';
import '../../services/shop_scan/shop_video.dart';
import '../../utils/currency.dart';
import '../../utils/dialogs.dart';
import '../../widgets/permission_gate.dart';
import 'scan_talk.dart';
import 'shop_capture_screen.dart';
import 'widgets/scan_check_step.dart';
import 'widgets/scan_finish_step.dart';
import 'widgets/scan_reading_step.dart';
import 'widgets/scan_start_step.dart';

enum _Stage { start, reading, checking, finish, saving, done }

/// Lists a shop's products from a video, photos and what the owner says.
///
/// Nothing reaches the catalogue that was not confirmed on the way, and
/// leaving half way loses nothing: what is left waits on this device.
class ShopScanScreen extends StatelessWidget {
  const ShopScanScreen({
    super.key,
    this.createController,
    this.createVoice = _deviceVoice,
    this.film,
    this.pickPhotos,
    this.pickVideo,
  });

  /// The phone's own voice. A whole shop read aloud would use up the free
  /// allowance of the assistant's nicer one.
  static NovaVoiceService _deviceVoice() =>
      NovaVoiceService(clipFor: (_) async => null);

  /// Injected in tests; the real ones are made on first use.
  final ShopScanController Function(ShopContext context)? createController;
  final NovaVoiceService Function() createVoice;
  final Future<ShopCapture?> Function(ShopScanWords words)? film;
  final Future<List<Uint8List>> Function()? pickPhotos;
  final Future<XFile?> Function()? pickVideo;

  @override
  Widget build(BuildContext context) => PermissionGate(
    permission: AppPermissions.addProducts,
    featureName: 'Add products by video',
    child: _ShopScan(this),
  );
}

class _ShopScan extends StatefulWidget {
  const _ShopScan(this.screen);

  final ShopScanScreen screen;

  @override
  State<_ShopScan> createState() => _ShopScanState();
}

class _ShopScanState extends State<_ShopScan> {
  late final ShopScanController _scan;
  late final VoidCallback _stopDrops;
  final _scroll = ScrollController();

  _Stage _stage = _Stage.start;
  ScanLanguage _language = ScanLanguage.english;
  List<ShopScanItem> _draft = const [];
  Map<String, ProductModel> _known = const {};
  NovaVoiceService? _voice;
  bool _dropping = false;

  String? _location;
  bool _useGst = false;
  String _error = '';
  int _saved = 0;
  int _toSave = 0;

  ShopScanWords get _words =>
      ShopScanWords(_language, symbol: Money.symbolOf(context, listen: false));

  @override
  void initState() {
    super.initState();
    final settings = context.read<SettingsProvider>();
    final categories = context.read<CategoryProvider>().categories;
    final shop = ShopContext(
      shopType: shopTypePresetById(settings.shopType)?.label ?? '',
      categories: [for (final c in categories) c.name],
      units: settings.units,
    );
    final company = context.read<AuthProvider>().currentUser?.companyId ?? '';
    _scan =
        widget.screen.createController?.call(shop) ??
        ShopScanController(companyId: company, context: shop);
    _stopDrops = media.listenForDrops(
      onHover: (over) {
        if (mounted) setState(() => _dropping = over);
      },
      onFiles: _dropped,
    );
    unawaited(_prepare());
  }

  Future<void> _prepare() async {
    unawaited(_scan.loadAllowance());
    unawaited(_loadCatalogue());
    final language = await ShopScanWords.savedLanguage();
    final draft = await _scan.drafts.load(_scan.companyId);
    if (!mounted) return;
    setState(() {
      _language = language;
      _draft = draft;
    });
  }

  /// All of it: the list screens show is only the first page, and a product
  /// missing from the comparison would be listed a second time.
  Future<void> _loadCatalogue() async {
    try {
      final all = await context.read<ProductProvider>().fullCatalog();
      if (!mounted) return;
      _known = {for (final p in all) p.id: p};
      _scan.setCatalogue(all);
    } catch (_) {
      // Without it nothing is marked as already listed; the owner still sees
      // every product before it is saved.
    }
  }

  @override
  void dispose() {
    _stopDrops();
    _scroll.dispose();
    _voice?.dispose();
    _scan.dispose();
    super.dispose();
  }

  void _go(_Stage stage) {
    if (!mounted) return;
    setState(() => _stage = stage);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _say(String message) => ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(message)));

  // ---------------------------------------------------------------------------
  // Getting pictures
  // ---------------------------------------------------------------------------

  Future<void> _film() async {
    final film = widget.screen.film;
    final got = film != null
        ? await film(_words)
        : await Navigator.of(context).push<ShopCapture>(
            MaterialPageRoute(
              fullscreenDialog: true,
              builder: (_) => ShopCaptureScreen(words: _words),
            ),
          );
    if (got == null || !mounted) return;
    if (got.video case final video?) return _useVideo(video);
    return _usePhotos(got.photos);
  }

  Future<void> _photos() async {
    try {
      final pick = widget.screen.pickPhotos;
      final List<Uint8List> photos;
      if (pick != null) {
        photos = await pick();
      } else {
        final chosen = await ImagePicker().pickMultiImage(
          maxWidth: kPhotoSide.toDouble(),
          maxHeight: kPhotoSide.toDouble(),
          imageQuality: (kPhotoQuality * 100).round(),
          limit: ShopScanController.maxPhotosPicked,
        );
        photos = [for (final file in chosen) await file.readAsBytes()];
      }
      if (mounted && photos.isNotEmpty) await _usePhotos(photos);
    } catch (_) {
      if (mounted) _say(_words.problem(''));
    }
  }

  Future<void> _video() async {
    try {
      final pick = widget.screen.pickVideo;
      final file = pick != null
          ? await pick()
          : await ImagePicker().pickVideo(source: ImageSource.gallery);
      if (file != null && mounted) await _useVideo(file);
    } catch (_) {
      if (mounted) _say(_words.badVideo);
    }
  }

  Future<void> _dropped(List<XFile> files) async {
    if (_stage != _Stage.start && _stage != _Stage.reading) return;
    final photos = <Uint8List>[];
    for (final file in files) {
      final type = file.mimeType ?? '';
      if (type.startsWith('video/')) {
        unawaited(_useVideo(file));
      } else if (type.startsWith('image/')) {
        photos.add(await file.readAsBytes());
      }
    }
    if (photos.isNotEmpty && mounted) await _usePhotos(photos);
  }

  /// Products left from last time join whatever is added now.
  void _takeDraft() {
    if (_draft.isEmpty) return;
    _scan.restore(_draft);
    _draft = const [];
  }

  Future<void> _usePhotos(List<Uint8List> photos) async {
    if (photos.isEmpty) return;
    _takeDraft();
    _go(_Stage.reading);
    final kept = await _scan.addPhotos(photos);
    if (mounted && kept == 0) _say(_words.samePhotos);
  }

  Future<void> _useVideo(XFile file) async {
    _takeDraft();
    _go(_Stage.reading);
    try {
      await _scan.addVideo(file);
    } on ShopVideoException {
      if (!mounted) return;
      _say(_words.badVideo);
      if (_scan.pieces.isEmpty && _scan.items.isEmpty) _go(_Stage.start);
    }
  }

  // ---------------------------------------------------------------------------
  // Start
  // ---------------------------------------------------------------------------

  void _setLanguage(ScanLanguage language) {
    setState(() => _language = language);
    unawaited(ShopScanWords.saveLanguage(language));
  }

  void _listen() {
    final voice = _voice ??= widget.screen.createVoice();
    unawaited(
      ScanTalk(voice).say(_words.aloud((w) => '${w.headline}. ${w.intro}')),
    );
  }

  Future<void> _discardDraft() async {
    final w = _words;
    final sure = await showConfirmDialog(
      context,
      title: w.startOver,
      message: w.startOverAsk,
      confirmLabel: w.startOver,
      cancelLabel: w.keep,
    );
    if (!sure || !mounted) return;
    setState(() => _draft = const []);
    await _scan.clear();
    unawaited(_loadCatalogue());
  }

  void _carryOn() {
    _takeDraft();
    _go(_scan.waiting.isEmpty ? _Stage.finish : _Stage.checking);
  }

  void _checked(bool talking) {
    _go(_Stage.finish);
    final ready = _scan.confirmed.length;
    if (!talking || ready == 0) return;
    // Whoever has been listening should not have to look to know it is over.
    final voice = _voice ??= widget.screen.createVoice();
    unawaited(ScanTalk(voice).say(_words.aloud((w) => w.readyToSave(ready))));
  }

  // ---------------------------------------------------------------------------
  // Saving
  // ---------------------------------------------------------------------------

  ShopScanSaver _saver() => ShopScanSaver(
    products: context.read<ProductProvider>(),
    categories: context.read<CategoryProvider>(),
    settings: context.read<SettingsProvider>(),
    stock: context.read<StockProvider>(),
    user: context.read<AuthProvider>().currentUser,
  );

  Future<void> _save() async {
    final saver = _saver();
    final items = _scan.confirmed;
    setState(() {
      _error = '';
      _saved = 0;
      _toSave = items.length;
    });
    _go(_Stage.saving);
    final result = await saver.save(
      items,
      location: _location ?? saver.defaultLocation,
      useGst: _useGst,
      onSaved: (item) {
        _scan.saved(item);
        if (mounted) setState(() => _saved++);
      },
    );
    if (!mounted) return;
    if (result.isComplete) {
      unawaited(_loadCatalogue());
      return _go(_Stage.done);
    }
    final w = _words;
    _error = result.offline
        ? w.savingOffline
        : _language == ScanLanguage.english && result.error!.isNotEmpty
        ? result.error!
        : w.savingFailed;
    _go(_Stage.finish);
  }

  void _another() {
    unawaited(_scan.clear());
    setState(() => _error = '');
    _go(_Stage.start);
    unawaited(_film());
  }

  void _seeProducts() {
    final navigator = Navigator.of(context);
    if (navigator.canPop()) navigator.popUntil((route) => route.isFirst);
    context.pushAppRoute(AppRoutes.productList);
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  void _back() {
    switch (_stage) {
      case _Stage.checking:
        _go(_scan.pieces.isEmpty ? _Stage.finish : _Stage.reading);
      case _Stage.finish when _scan.waiting.isNotEmpty:
        _go(_Stage.checking);
      case _Stage.saving:
        break;
      case _Stage.start when _hasWork:
        _carryOn();
      default:
        _leave();
    }
  }

  /// Products found on this visit that are not saved yet.
  bool get _hasWork => _scan.waiting.isNotEmpty || _scan.confirmed.isNotEmpty;

  void _leave() {
    if (_hasWork) {
      unawaited(_scan.saveDraft());
      _say(_words.leaveNote);
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final w = _words;
    final checking = _stage == _Stage.checking;
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= 900;
    return PopScope(
      canPop: _stage == _Stage.start && !_hasWork || _stage == _Stage.done,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _back();
      },
      child: Scaffold(
        backgroundColor: AppTheme.bg(context),
        appBar: AppBar(
          title: Text(w.title),
          leading: _stage == _Stage.saving
              ? const SizedBox.shrink()
              : IconButton(
                  tooltip: w.back,
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.arrow_back_rounded),
                ),
        ),
        body: Container(
          // As tall as the screen, however short the step on it.
          constraints: const BoxConstraints.expand(),
          decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(context)),
          child: SafeArea(
            child: checking
                ? Padding(
                    padding: EdgeInsets.fromLTRB(
                      wide ? 32 : 16,
                      10,
                      wide ? 32 : 16,
                      4,
                    ),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1080),
                        child: ScanCheckStep(
                          controller: _scan,
                          words: w,
                          productById: (id) => _known[id],
                          onFinished: _checked,
                          createVoice: widget.screen.createVoice,
                        ),
                      ),
                    ),
                  )
                : SingleChildScrollView(
                    controller: _scroll,
                    padding: EdgeInsets.fromLTRB(
                      wide ? 32 : 18,
                      14,
                      wide ? 32 : 18,
                      28,
                    ),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth:
                              _stage == _Stage.start || _stage == _Stage.reading
                              ? 1040
                              : 540,
                        ),
                        child: _step(w),
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  Widget _step(ShopScanWords w) {
    switch (_stage) {
      case _Stage.start:
      case _Stage.checking:
        return ListenableBuilder(
          listenable: _scan,
          builder: (context, _) => ScanStartStep(
            words: w,
            onLanguage: _setLanguage,
            onListen: _listen,
            onFilm: _film,
            onPhotos: _photos,
            onVideo: _video,
            unfinished:
                _draft.length + _scan.waiting.length + _scan.confirmed.length,
            onCarryOn: _carryOn,
            onDiscard: _discardDraft,
            photosLeft: _scan.photosLeft,
            monthlyPhotos: _scan.monthlyPhotos,
            // A phone's browser is still a phone.
            canDrop: kIsWeb && MediaQuery.sizeOf(context).width >= 900,
            isDropping: _dropping,
          ),
        );
      case _Stage.reading:
        return ScanReadingStep(
          controller: _scan,
          words: w,
          onCheck: () => _go(_Stage.checking),
          onAddMore: () => _go(_Stage.start),
        );
      case _Stage.finish:
        final settings = context.watch<SettingsProvider>();
        return ListenableBuilder(
          listenable: _scan,
          builder: (context, _) => ScanFinishStep(
            controller: _scan,
            words: w,
            locations: settings.locations,
            location: _location ?? _saver().defaultLocation,
            onLocation: (place) => setState(() => _location = place),
            offersGst: context
                .watch<BillingSettingsProvider>()
                .settings
                .enableTax,
            useGst: _useGst,
            onGst: (on) => setState(() => _useGst = on),
            error: _error,
            onSave: _save,
            onAddMore: () => _go(_Stage.start),
            onLookAgain: () {
              _scan.reviewSkipped();
              _go(_Stage.checking);
            },
          ),
        );
      case _Stage.saving:
        return ScanSavingStep(words: w, done: _saved, total: _toSave);
      case _Stage.done:
        return ScanDoneStep(
          words: w,
          count: _toSave,
          onAnother: _another,
          onSeeProducts: _seeProducts,
        );
    }
  }
}
