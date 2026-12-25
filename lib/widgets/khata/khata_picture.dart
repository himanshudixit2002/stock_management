import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show Uint8List, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../config/theme.dart';
import '../../models/billing_settings_model.dart';
import '../../models/khata_model.dart';
import '../../providers/billing_settings_provider.dart';
import '../../services/file_helper.dart' as file_helper;
import '../../services/khata_service.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/dialogs.dart';
import '../../utils/khata.dart';
import '../../utils/khata_words.dart';
import '../../utils/responsive.dart';
import '../../utils/upi_payment_helper.dart';
import '../../utils/whatsapp_share.dart';
import '../../utils/whatsapp_share_ui.dart';
import '../animations.dart';
import '../show_sheet.dart';
import '../upi_qr_view.dart';
import 'khata_data.dart';
import 'khata_paper.dart';
import 'khata_share.dart';

/// Shows the open page as a picture to send. People know their own page at once,
/// and a picture can be read by somebody who does not open files.
Future<void> showKhataPicture(BuildContext context, KhataParty party) =>
    showSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: Responsive.sheetConstraints(context),
      backgroundColor: Colors.transparent,
      builder: (_) => _PictureSheet(party: party),
    );

class _PictureSheet extends StatefulWidget {
  const _PictureSheet({required this.party});

  final KhataParty party;

  @override
  State<_PictureSheet> createState() => _PictureSheetState();
}

class _PictureSheetState extends State<_PictureSheet> {
  final _picture = GlobalKey();
  bool _busy = false;

  /// Null is the last page.
  int? _number;

  /// A browser on a computer. Some of those have a list to share with too, but
  /// without WhatsApp in it: the picture is saved, and goes into the chat by hand.
  static bool get _saves =>
      kIsWeb &&
      defaultTargetPlatform != TargetPlatform.android &&
      defaultTargetPlatform != TargetPlatform.iOS;

  Future<void> _send() async {
    if (_busy) return;
    setState(() => _busy = true);
    final Uint8List picture;
    try {
      final box =
          _picture.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      final image = await box?.toImage(pixelRatio: 3);
      final bytes = await image?.toByteData(format: ui.ImageByteFormat.png);
      image?.dispose();
      picture = bytes!.buffer.asUint8List();
    } catch (_) {
      if (mounted) showErrorSnackBar(context, 'Could not make the picture.');
      return;
    } finally {
      // Not while the list to share with is open: that can stay open for long.
      if (mounted) setState(() => _busy = false);
    }
    final name = 'khata ${widget.party.name.trim()}.png';
    try {
      if (_saves) {
        await file_helper.saveAndShareFile(name, picture);
        if (!mounted) return;
        final navigator = Navigator.of(context);
        navigator.pop();
        showSuccessSnackBar(
          navigator.context,
          'Saved as "$name". Now put it into the chat.',
        );
        return;
      }
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile.fromData(picture, mimeType: 'image/png', name: name)],
          fileNameOverrides: [name],
        ),
      );
    } catch (_) {
      if (mounted) showErrorSnackBar(context, 'Could not send the picture.');
    }
  }

  Future<void> _sendText(List<KhataLine> lines, KhataModel? khata) async {
    final bs = context.read<BillingSettingsProvider>().settings;
    final phone = customerPhoneNow(
      context,
      widget.party.id,
      widget.party.phone,
    );
    final language = await languageFor(context, widget.party.id);
    if (language == null || !mounted) return;
    final sent = await WhatsAppShare.shareText(
      phone: phone,
      message: khataMessage(
        name: widget.party.name,
        lines: lines,
        bs: bs,
        khata: khata,
        language: language,
      ),
    );
    if (!sent && mounted) {
      showErrorSnackBar(context, 'Could not open WhatsApp.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final bs = context.watch<BillingSettingsProvider>().settings;
    final view = khataView(context, widget.party.id, side: widget.party.side);
    final lines = view.lines;
    final pages = khataPages(lines, matched: view.khata?.matchedOn);
    final number = (_number ?? pages.length).clamp(1, pages.length);
    return SlideUpSheet(
      title: 'Send the page',
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * .52,
              ),
              child: FittedBox(
                child: RepaintBoundary(
                  key: _picture,
                  child: KhataPicture(
                    party: widget.party,
                    page: pages[number - 1],
                    khata: view.khata,
                    owed: number == pages.length ? toPaise(view.owed) : null,
                    bs: bs,
                  ),
                ),
              ),
            ),
          ),
          if (pages.length > 1)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  tooltip: 'Page before',
                  onPressed: number > 1
                      ? () => setState(() => _number = number - 1)
                      : null,
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                Text('Page $number of ${pages.length}'),
                IconButton(
                  tooltip: 'Next page',
                  onPressed: number < pages.length
                      ? () => setState(() => _number = number + 1)
                      : null,
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ],
            )
          else
            const SizedBox(height: 14),
          ShimmerButton(
            label: _busy ? 'One moment' : 'Send the picture',
            icon: Icons.photo_rounded,
            onPressed: _busy ? null : _send,
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => _sendText(lines, view.khata),
            icon: const Icon(Icons.chat_rounded, size: 18),
            label: const Text('Send as text on WhatsApp'),
          ),
          if (_saves)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                'On a computer the picture is saved. Then put it into the chat.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  color: AppTheme.textSec(context),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// What is sent: the shop on the red cloth, the page, and how to pay.
///
/// The same from every phone. Neither its width nor its letters follow the
/// settings of whoever sends it.
class KhataPicture extends StatelessWidget {
  const KhataPicture({
    super.key,
    required this.party,
    required this.page,
    required this.khata,
    required this.owed,
    required this.bs,
  });

  final KhataParty party;
  final KhataPage page;
  final KhataModel? khata;

  /// In paise. Null under an old page, which is not how things stand.
  final int? owed;
  final BillingSettings bs;

  static const double width = 400;

  @override
  Widget build(BuildContext context) {
    final symbol = Money.symbolOrFallback(bs.currencySymbol);
    // Whoever gets it reads "you" as themselves.
    final words = KhataWords(party.side, symbol).forThem;
    final owed = this.owed;
    final shop = bs.businessName.trim();
    final payable = owed != null && owed > 0;
    final code = payable
        ? UpiPaymentHelper.payloadForCustomerDue(
            settings: bs,
            amount: fromPaise(owed),
            transactionNote: party.name,
          )
        : '';
    return MediaQuery.withNoTextScaling(
      child: ColoredBox(
        color: KhataPaint.clothFoot,
        child: SizedBox(
          width: width,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              KhataBook(
                flat: true,
                head: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (shop.isNotEmpty)
                        Text(
                          shop,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13.5,
                            color: KhataPaint.stitch,
                          ),
                        ),
                      Text(
                        party.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.display(24, color: AppTheme.cream),
                      ),
                      Text(
                        AppDates.day.format(DateTime.now()),
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: KhataPaint.stitch,
                        ),
                      ),
                    ],
                  ),
                ),
                child: KhataPaper(
                  page: page,
                  words: words,
                  khata: khata,
                  leastRows: 4,
                  stamp: owed == 0 && page.lines.isNotEmpty
                      ? KhataStamp.dry
                      : KhataStamp.none,
                ),
              ),
              if (owed != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 8, 18, 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              // Read by the other side: the words turn round.
                              owed > 0
                                  ? 'Left to pay'
                                  : owed < 0
                                  ? 'We hold for you'
                                  : 'All clear. Thank you!',
                              style: const TextStyle(
                                fontSize: 13.5,
                                color: KhataPaint.stitch,
                              ),
                            ),
                            if (owed != 0)
                              Text(
                                words.money(owed.abs()),
                                style: AppTheme.display(
                                  32,
                                  color: AppTheme.cream,
                                ),
                              ),
                            if (code.isNotEmpty)
                              Text(
                                'UPI ${bs.upiId.trim()}',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: AppTheme.cream,
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (code.isNotEmpty) UpiQrView(data: code, size: 96),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
