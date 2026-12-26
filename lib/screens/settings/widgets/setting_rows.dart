import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../config/motion.dart';
import '../../../config/theme.dart';
import '../../../utils/app_news.dart';
import '../../../widgets/animations.dart';
import '../../../widgets/brand/toy_block.dart';
import '../../../widgets/glass_panel.dart';
import '../../pos/widgets/pos_ui.dart';

/// The block in front of a setting, and the room after it. The line between two
/// settings starts where their words do.
const double _block = 40;
const double _blockGap = 12;

/// A card of settings with its title above it.
class SettingCard extends StatelessWidget {
  const SettingCard({
    super.key,
    required this.title,
    required this.children,
    this.hint,
    this.flashing = false,
  });

  final String title;
  final String? hint;
  final List<Widget> children;

  /// Lit up for a moment, when search brought somebody here.
  final bool flashing;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              container: true,
              header: true,
              child: Text(title, style: Theme.of(context).textTheme.titleLarge),
            ),
            if (hint != null)
              Text(
                hint!,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.4,
                  color: AppTheme.textSec(context),
                ),
              ),
          ],
        ),
      ),
      AnimatedContainer(
        duration: reduceMotion(context)
            ? Duration.zero
            : const Duration(milliseconds: 240),
        // Drawn over the card. Around it, all of these cards began two pixels
        // further in than those of the other pages.
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppTheme.radiusLG),
          border: Border.all(
            width: 2,
            color: flashing ? AppTheme.primary(context) : Colors.transparent,
          ),
        ),
        child: GlassPanel(
          useContentVariant: true,
          padding: EdgeInsets.zero,
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              children: [
                for (final (i, child) in children.indexed) ...[
                  if (i > 0) const Divider(indent: 16 + _block + _blockGap),
                  child,
                ],
              ],
            ),
          ),
        ),
      ),
    ],
  );
}

/// One setting with what it is set to now. A tap changes only this one.
class SettingRow extends StatelessWidget {
  const SettingRow({
    super.key,
    required this.icon,
    required this.title,
    required this.value,
    this.subtitle,
    this.empty = 'Not added yet',
    this.calm = false,
    this.warning,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String value;
  final String? subtitle;

  /// Said in place of an empty [value].
  final String empty;

  /// Leaving it empty is fine, so nobody is nudged to fill it.
  final bool calm;

  /// What is wrong with [value].
  final String? warning;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final missing = value.trim().isEmpty;
    return Semantics(
      button: onTap != null,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 60),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
            child: Row(
              children: [
                ToyBlock(
                  icon: icon,
                  color: AppTheme.primary(context),
                  size: _block,
                ),
                const SizedBox(width: _blockGap),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textPri(context),
                        ),
                      ),
                      Text(
                        missing ? empty : value,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.4,
                          fontWeight: missing && !calm
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: missing && !calm
                              ? AppTheme.warning(context)
                              : AppTheme.textSec(context),
                        ),
                      ),
                      if (subtitle != null)
                        Text(
                          subtitle!,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.4,
                            color: AppTheme.textTer(context),
                          ),
                        ),
                      if (warning != null)
                        Text(
                          warning!,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.4,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.danger(context),
                          ),
                        ),
                    ],
                  ),
                ),
                if (onTap != null)
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 24,
                    color: AppTheme.textTer(context),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A setting that is on or off, saved the moment it is touched.
class SettingSwitch extends StatelessWidget {
  const SettingSwitch({
    super.key,
    required this.icon,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: InkWell(
      onTap: onChanged == null
          ? null
          : () {
              HapticFeedback.selectionClick();
              onChanged!(!value);
            },
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 60),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 10, 8),
          child: Row(
            children: [
              ToyBlock(
                icon: icon,
                color: value
                    ? AppTheme.primary(context)
                    : AppTheme.iconMute(context),
                size: _block,
              ),
              const SizedBox(width: _blockGap),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textPri(context),
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.4,
                          color: AppTheme.textSec(context),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Switch(value: value, onChanged: onChanged),
            ],
          ),
        ),
      ),
    ),
  );
}

/// One box of [showFieldsSetting].
class FieldSpec {
  const FieldSpec(
    this.label,
    this.value, {
    this.hint,
    this.keyboard,
    this.capitals = TextCapitalization.none,
    this.formatters = const [],
    this.lines = 1,
    this.max,
  });

  final String label;
  final String value;
  final String? hint;
  final TextInputType? keyboard;
  final TextCapitalization capitals;
  final List<TextInputFormatter> formatters;
  final int lines;
  final int? max;
}

/// Changes one line of text. [check] says what is wrong with it, in words.
Future<void> showTextSetting(
  BuildContext context, {
  required String title,
  required String value,
  required Future<bool> Function(String text) onSave,
  String? help,
  String? hint,
  String? Function(String text)? check,
  TextInputType? keyboard,
  TextCapitalization capitals = TextCapitalization.none,
  int lines = 1,
  int? max,
}) => showFieldsSetting(
  context,
  title: title,
  help: help,
  fields: [
    FieldSpec(
      title,
      value,
      hint: hint,
      keyboard: keyboard ?? (lines > 1 ? TextInputType.multiline : null),
      capitals: capitals,
      lines: lines,
      max: max,
    ),
  ],
  check: check == null ? null : (v) => check(v.first),
  onSave: (v) => onSave(v.first),
);

/// Changes a few that belong together, such as a bank account.
Future<void> showFieldsSetting(
  BuildContext context, {
  required String title,
  required List<FieldSpec> fields,
  required Future<bool> Function(List<String> values) onSave,
  String? help,
  String? Function(List<String> values)? check,
}) => showPosPanel<void>(
  context,
  maxWidth: 460,
  builder: (_) => _Fields(
    title: title,
    fields: fields,
    onSave: onSave,
    help: help,
    check: check,
  ),
);

class _Fields extends StatefulWidget {
  const _Fields({
    required this.title,
    required this.fields,
    required this.onSave,
    this.help,
    this.check,
  });

  final String title;
  final List<FieldSpec> fields;
  final Future<bool> Function(List<String> values) onSave;
  final String? help;
  final String? Function(List<String> values)? check;

  @override
  State<_Fields> createState() => _FieldsState();
}

class _FieldsState extends State<_Fields> {
  late final List<TextEditingController> _boxes = [
    for (final f in widget.fields) TextEditingController(text: f.value),
  ];
  late final List<FocusNode> _focus = [for (final _ in _boxes) FocusNode()];
  int _last = 0;
  bool _saving = false;
  String? _wrong;

  @override
  void initState() {
    super.initState();
    for (final (i, node) in _focus.indexed) {
      node.addListener(() {
        if (node.hasFocus) _last = i;
      });
    }
  }

  @override
  void dispose() {
    for (final b in _boxes) {
      b.dispose();
    }
    for (final f in _focus) {
      f.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final values = [for (final b in _boxes) b.text.trim()];
    final wrong = widget.check?.call(values);
    if (wrong != null) {
      HapticFeedback.mediumImpact();
      setState(() => _wrong = wrong);
      // Straight back to typing, where it was left.
      _focus[_last].requestFocus();
      return;
    }
    setState(() {
      _wrong = null;
      _saving = true;
    });
    final ok = await widget.onSave(values);
    if (!mounted) return;
    if (ok) {
      AppNews.done('Saved: ${widget.title}');
      HapticFeedback.lightImpact();
      Navigator.pop(context);
    } else {
      // Kept open with what was typed: it is not lost, and Save can be tried
      // again.
      setState(() {
        _saving = false;
        _wrong = 'Not saved. Check your internet and try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) => PosPanel(
    title: widget.title,
    footer: ShimmerButton(
      key: const Key('setting-save'),
      label: _saving ? 'Saving…' : 'Save',
      onPressed: _saving ? null : _save,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        if (widget.help != null)
          Text(
            widget.help!,
            style: TextStyle(
              fontSize: 14,
              height: 1.45,
              color: AppTheme.textSec(context),
            ),
          ),
        for (final (i, f) in widget.fields.indexed)
          TextField(
            key: Key('setting-field-$i'),
            controller: _boxes[i],
            focusNode: _focus[i],
            // Add to what is there. Selected, one letter would wipe it.
            selectAllOnFocus: false,
            autofocus: i == 0,
            keyboardType: f.keyboard,
            textCapitalization: f.capitals,
            inputFormatters: [
              ...f.formatters,
              if (f.max case final max?) LengthLimitingTextInputFormatter(max),
            ],
            minLines: 1,
            maxLines: f.lines,
            textInputAction: f.lines > 1
                ? TextInputAction.newline
                : i == widget.fields.length - 1
                ? TextInputAction.done
                : TextInputAction.next,
            onChanged: (_) {
              if (_wrong != null) setState(() => _wrong = null);
            },
            onSubmitted: f.lines == 1 && i == widget.fields.length - 1
                ? (_) => _save()
                : null,
            decoration: InputDecoration(
              labelText: f.label,
              hintText: f.hint,
              floatingLabelBehavior: FloatingLabelBehavior.always,
            ),
          ),
        if (_wrong != null) PosNotice(_wrong!, tone: PosTone.danger),
      ],
    ),
  );
}

/// Picks one of a few. Choosing it is saving it.
Future<void> showChoiceSetting<T>(
  BuildContext context, {
  required String title,
  required Map<T, String> choices,
  required T? selected,
  required Future<bool> Function(T value) onSave,
  String? help,
  String? other,
  T? Function(String text)? parseOther,
}) => showPosPanel<void>(
  context,
  maxWidth: 420,
  builder: (context) => _Choices<T>(
    title: title,
    choices: choices,
    selected: selected,
    onSave: onSave,
    help: help,
    other: other,
    parseOther: parseOther,
  ),
);

class _Choices<T> extends StatefulWidget {
  const _Choices({
    required this.title,
    required this.choices,
    required this.selected,
    required this.onSave,
    this.help,
    this.other,
    this.parseOther,
  });

  final String title;
  final Map<T, String> choices;
  final T? selected;
  final Future<bool> Function(T value) onSave;
  final String? help;
  final String? other;
  final T? Function(String text)? parseOther;

  @override
  State<_Choices<T>> createState() => _ChoicesState<T>();
}

class _ChoicesState<T> extends State<_Choices<T>> {
  T? _saving;
  final _other = TextEditingController();
  bool _typing = false;
  bool _wrong = false;
  bool _failed = false;

  @override
  void dispose() {
    _other.dispose();
    super.dispose();
  }

  Future<void> _choose(T value) async {
    if (_saving != null) return;
    HapticFeedback.selectionClick();
    if (value == widget.selected) {
      Navigator.pop(context);
      return;
    }
    setState(() {
      _saving = value;
      _failed = false;
    });
    final ok = await widget.onSave(value);
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context);
    } else {
      setState(() {
        _saving = null;
        _failed = true;
      });
    }
  }

  void _useOther() {
    final value = widget.parseOther?.call(_other.text);
    if (value == null) {
      setState(() => _wrong = true);
    } else {
      _choose(value);
    }
  }

  @override
  Widget build(BuildContext context) => PosPanel(
    title: widget.title,
    padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.help != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Text(
              widget.help!,
              style: TextStyle(
                fontSize: 14,
                height: 1.45,
                color: AppTheme.textSec(context),
              ),
            ),
          ),
        for (final e in widget.choices.entries)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
            title: Text(
              e.value,
              style: TextStyle(
                fontSize: 15,
                fontWeight: e.key == widget.selected
                    ? FontWeight.w600
                    : FontWeight.w400,
              ),
            ),
            selected: e.key == widget.selected,
            trailing: _saving == e.key
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : e.key == widget.selected
                ? Icon(Icons.check_rounded, color: AppTheme.primary(context))
                : null,
            onTap: () => _choose(e.key),
          ),
        if (widget.other != null && !_typing)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
            title: Text(
              widget.other!,
              style: TextStyle(
                fontSize: 15,
                color: AppTheme.primaryText(context),
              ),
            ),
            onTap: () => setState(() => _typing = true),
          ),
        if (_typing)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                Expanded(
                  child: TextField(
                    controller: _other,
                    autofocus: true,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onSubmitted: (_) => _useOther(),
                    onChanged: (_) => setState(() => _wrong = false),
                    decoration: InputDecoration(
                      labelText: widget.other,
                      errorText: _wrong ? 'Write a number up to 100' : null,
                    ),
                  ),
                ),
                ShimmerButton(
                  label: 'Save',
                  fullWidth: false,
                  onPressed: _useOther,
                ),
              ],
            ),
          ),
        if (_failed)
          const Padding(
            padding: EdgeInsets.fromLTRB(12, 12, 12, 0),
            child: PosNotice(
              'Not saved. Check your internet and try again.',
              tone: PosTone.danger,
            ),
          ),
      ],
    ),
  );
}
