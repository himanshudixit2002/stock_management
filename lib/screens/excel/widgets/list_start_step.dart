import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../widgets/animations.dart';
import '../../../widgets/brand/tied_bundle.dart';
import '../../../widgets/brand/toy_elephant.dart';
import '../bring_list_controller.dart';
import 'list_answers.dart';

/// Where a list begins: choose a file, or paste it.
class ListStartStep extends StatelessWidget {
  const ListStartStep({
    super.key,
    required this.controller,
    required this.dropping,
    required this.onFile,
    required this.onEmptyFile,
  });

  final BringListController controller;

  /// A file is held over the page.
  final bool dropping;
  final VoidCallback onFile;
  final VoidCallback onEmptyFile;

  @override
  Widget build(BuildContext context) {
    final busy = controller.isBusy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Scene(busy: busy, waiting: dropping),
        const SizedBox(height: 22),
        BigQuestion(
          busy
              ? 'Reading your list …'
              : dropping
              ? 'Let it go here'
              : 'Bring your goods in one go',
          note: busy
              ? controller.title
              : 'From Excel, Tally, Vyapar, WhatsApp or a notebook. Nothing '
                    'goes into your shop before you say so.',
        ),
        if (controller.error.isNotEmpty) ListProblem(controller.error),
        const SizedBox(height: 20),
        ShimmerButton(
          label: 'Choose a file',
          icon: Icons.folder_open_rounded,
          onPressed: busy ? null : onFile,
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 52,
          child: OutlinedButton.icon(
            onPressed: busy ? null : controller.openPaste,
            icon: const Icon(Icons.content_paste_rounded),
            label: const Text('Paste or type a list'),
          ),
        ),
        const SizedBox(height: 4),
        TextButton(
          onPressed: busy ? null : onEmptyFile,
          child: const Text('I have no list. Give me an empty one'),
        ),
      ],
    );
  }
}

/// What went wrong, where the person is looking.
class ListProblem extends StatelessWidget {
  const ListProblem(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.tint(context, AppTheme.danger(context)),
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 15,
          height: 1.4,
          color: AppTheme.textPri(context),
        ),
      ),
    ),
  );
}

/// The elephant with an empty crate, and a list on the wall beside it.
class _Scene extends StatelessWidget {
  const _Scene({required this.busy, required this.waiting});

  final bool busy;
  final bool waiting;

  @override
  Widget build(BuildContext context) => Container(
    height: 184,
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: AppTheme.peacock,
      borderRadius: BorderRadius.circular(AppTheme.radiusLG),
    ),
    child: Stack(
      children: [
        const Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: 28,
          child: ColoredBox(color: AppTheme.sceneFloor),
        ),
        Positioned.fill(
          child: Row(
            children: [
              Expanded(
                flex: 6,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: busy
                        ? const RollingElephant(width: 150)
                        : ToyElephant(
                            width: 158,
                            load: ElephantLoad.crate,
                            happy: waiting,
                          ),
                  ),
                ),
              ),
              Expanded(
                flex: 4,
                child: Center(
                  child: Transform.rotate(
                    angle: .06,
                    child: const ListPaper(width: 96),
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

/// A field for what somebody wrote on WhatsApp or in a notebook.
class ListPasteStep extends StatefulWidget {
  const ListPasteStep({super.key, required this.controller});

  final BringListController controller;

  @override
  State<ListPasteStep> createState() => _ListPasteStepState();
}

class _ListPasteStepState extends State<ListPasteStep> {
  late final _text = TextEditingController(text: widget.controller.pasted);

  @override
  void initState() {
    super.initState();
    _text.addListener(() => widget.controller.pasted = _text.text);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const BigQuestion(
        'Put the list here',
        note: 'One thing on each line, as you would write it.',
      ),
      const SizedBox(height: 16),
      TextField(
        controller: _text,
        minLines: 9,
        maxLines: 16,
        maxLength: 200000,
        buildCounter:
            (_, {required currentLength, required isFocused, maxLength}) =>
                null,
        autofocus: true,
        keyboardType: TextInputType.multiline,
        style: const TextStyle(fontSize: 17, height: 1.5),
        decoration: const InputDecoration(
          hintText:
              'Parle G 10rs 24 pcs\nMaggi 14 rs 3 box (24)\nSugar 45/kg 50 kg',
          alignLabelWithHint: true,
          contentPadding: EdgeInsets.all(16),
        ),
      ),
      if (widget.controller.error.isNotEmpty)
        ListProblem(widget.controller.error),
      const SizedBox(height: 14),
      Text(
        'You can also copy cells out of any Excel or Google sheet.',
        style: TextStyle(fontSize: 15, color: AppTheme.textSec(context)),
      ),
    ],
  );
}
