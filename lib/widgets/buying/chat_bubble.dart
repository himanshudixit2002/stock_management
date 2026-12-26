import 'package:flutter/material.dart';

import '../../config/theme.dart';

/// Words as they arrive in a chat. A long list shows its beginning until
/// somebody wants all of it.
class ChatBubble extends StatefulWidget {
  const ChatBubble(this.text, {super.key, this.lines = 7});

  final String text;
  final int lines;

  @override
  State<ChatBubble> createState() => _ChatBubbleState();
}

class _ChatBubbleState extends State<ChatBubble> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final long = '\n'.allMatches(widget.text).length + 1 > widget.lines + 1;
    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: AppTheme.card(context),
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(4),
              topRight: Radius.circular(AppTheme.radiusMD),
              bottomLeft: Radius.circular(AppTheme.radiusMD),
              bottomRight: Radius.circular(AppTheme.radiusMD),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.text,
                  maxLines: _all || !long ? null : widget.lines,
                  overflow: _all || !long ? null : TextOverflow.fade,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.45,
                    color: AppTheme.textPri(context),
                  ),
                ),
                if (long)
                  TextButton(
                    style: TextButton.styleFrom(padding: EdgeInsets.zero),
                    onPressed: () => setState(() => _all = !_all),
                    child: Text(_all ? 'Show less' : 'Show all of it'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
