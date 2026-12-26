import 'dart:async';

import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../models/invitation_model.dart';
import '../../../services/invitation_service.dart';
import '../../../utils/person_key.dart';
import '../../../widgets/animations.dart';
import '../../../widgets/brand/ticket.dart';
import '../../closed/closed_screen.dart' show ReachSupport;
import 'auth_frame.dart';

/// What somebody writes to us who has no invitation yet.
String askingForInvitation([String shopName = '']) {
  final name = shopName.trim();
  return 'I would like an invitation to SmartShelfKart for my shop'
      '${name.isEmpty ? '' : ', $name'}';
}

/// The first step to a new shop while they come in by invitation: which one it is.
///
/// It is looked at before anything else is asked. Somebody who filled in the whole
/// form and only then read that they cannot come in would have been fooled.
class InvitationStep extends StatefulWidget {
  const InvitationStep({
    super.key,
    required this.code,
    required this.onGood,
    this.shopName,
    this.service,
    this.why,
  });

  /// What is typed. The page keeps it.
  final TextEditingController code;

  /// The invitation counts. On to the form.
  final ValueChanged<Invitation> onGood;

  /// What their shop is called, when they have typed it before. It goes along
  /// when they ask for an invitation.
  final TextEditingController? shopName;

  final InvitationService? service;

  /// Why they are here again although it counted a moment ago.
  final String? why;

  @override
  State<InvitationStep> createState() => _InvitationStepState();
}

class _InvitationStepState extends State<InvitationStep> {
  late final _service = widget.service ?? InvitationService();
  late String? _why = widget.why;
  bool _looking = false;

  /// What was looked at last, so that nothing is asked twice by itself.
  String? _looked;

  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    if (widget.why != null) _looked = InvitationCode.read(widget.code.text);
    // One that came with the link needs no button.
    WidgetsBinding.instance.addPostFrameCallback((_) => _onTyped());
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  /// Looks by itself as soon as a whole code is there.
  void _onTyped() {
    if (!mounted) return;
    final code = InvitationCode.read(widget.code.text);
    if (code != null && code != _looked) unawaited(_look());
  }

  Future<void> _look() async {
    if (_looking) return;
    final typed = widget.code.text.trim();
    final code = InvitationCode.read(typed);
    if (code == null) {
      setState(() => _why = _whyOdd(typed));
      return;
    }
    setState(() {
      _looking = true;
      _why = null;
      _looked = code;
    });
    Invitation? found;
    String? why;
    try {
      found = await _service.find(code);
      why = found == null
          ? 'We do not know this invitation. Look at the letters again.'
          : found.whyNotHere;
    } catch (_) {
      why = 'Nobody answered. Check the internet and try again.';
    }
    if (!mounted) return;
    setState(() {
      _looking = false;
      _why = why;
    });
    if (found != null && why == null) {
      widget.onGood(found);
    } else {
      // They may have typed another one while this one was looked at.
      _onTyped();
    }
  }

  static String _whyOdd(String typed) {
    final signs = typed.replaceAll(RegExp(r'[\s-]'), '');
    if (signs.isEmpty) return 'Type the code of your invitation.';
    // The code of a shop. Helpers get one, and try it here.
    if (RegExp(r'^[A-Za-z0-9]{6}$').hasMatch(signs)) {
      return 'This is the code of a shop, not an invitation. If you work there, '
          'ask the owner for a key.';
    }
    return 'An invitation has 8 letters and digits. Look again.';
  }

  /// The code is typed on the ticket itself, as large as it stands on the one they got.
  Widget _ticket(BuildContext context) {
    // It is as wide as a phone, whatever size of letters somebody has chosen.
    final code = AppTheme.display(24, color: AppTheme.toyInk);
    return ListenableBuilder(
      listenable: _focus,
      builder: (context, field) => Ticket(
        edge: _why != null
            ? AppTheme.danger(context)
            : _focus.hasFocus
            ? AppTheme.marigoldDeep
            // As strong as the line around any other field.
            : AppTheme.toyInk.withValues(alpha: 0.45),
        child: field!,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          ExcludeSemantics(
            child: Text(
              'Your invitation',
              style: TextStyle(
                fontSize: 13,
                height: 1.3,
                fontWeight: FontWeight.w600,
                color: AppTheme.toyInk.withValues(alpha: 0.72),
              ),
            ),
          ),
          MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.25,
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    label: 'Your invitation, 8 letters and digits',
                    child: TextField(
                      controller: widget.code,
                      focusNode: _focus,
                      keyboardType: TextInputType.visiblePassword,
                      textCapitalization: TextCapitalization.characters,
                      textInputAction: TextInputAction.go,
                      autocorrect: false,
                      enableSuggestions: false,
                      inputFormatters: const [InvitationCodeFormatter()],
                      onChanged: (_) => _onTyped(),
                      onSubmitted: (_) => _look(),
                      cursorColor: AppTheme.toyInk,
                      style: code.copyWith(letterSpacing: 1.5),
                      decoration: InputDecoration(
                        isDense: true,
                        filled: false,
                        contentPadding: const EdgeInsets.symmetric(vertical: 2),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        hintText: '8 letters and digits',
                        hintMaxLines: 1,
                        hintStyle: TextStyle(
                          fontFamily: AppTheme.fontFamily,
                          fontSize: 16,
                          height: code.height,
                          fontWeight: FontWeight.w400,
                          letterSpacing: 0,
                          color: AppTheme.toyInk.withValues(alpha: 0.68),
                        ),
                      ),
                    ),
                  ),
                ),
                if (_looking)
                  const Padding(
                    padding: EdgeInsets.only(left: 8),
                    child: SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: AppTheme.peacock,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AuthError(_why),
      _ticket(context),
      const SizedBox(height: 14),
      ShimmerButton(
        label: _looking ? 'Looking…' : 'Go on',
        onPressed: _looking ? null : _look,
      ),
      const SizedBox(height: 18),
      Text(
        'No invitation yet? Ask us for one.',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 14, color: AppTheme.textSec(context)),
      ),
      const SizedBox(height: 10),
      ListenableBuilder(
        listenable: Listenable.merge([widget.shopName]),
        builder: (context, _) => ReachSupport(
          about: askingForInvitation(widget.shopName?.text ?? ''),
        ),
      ),
      const SizedBox(height: 14),
    ],
  );
}
