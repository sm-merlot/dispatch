import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../chat/shared_theme.dart';
import '../chat/state.dart';
import 'look_screen.dart' show ThemePreview;
import 'looks.dart';

/// A theme that was sent, as it looks, with what can be done with it.
class ThemeCard extends ConsumerWidget {
  const ThemeCard(this.shared, {super.key, required this.color, required this.mine});
  final SharedTheme shared;
  final Color color;

  /// Sent by the user, who has it already.
  final bool mine;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = Style.fromShared(shared);
    final chosen = ref.watch(lookProvider).value;
    final chat = ref.watch(openChatProvider)?.key;
    final looks = ref.read(lookProvider.notifier);
    final kept = style.ready || (chosen?.own.any((o) => o.style == style) ?? false);
    final here = chosen?.chats[chat] == style;
    final theme = (name: ChosenLook.freeName(chosen?.own ?? const [], shared.name), style: style);
    final button = TextButton.styleFrom(foregroundColor: color, disabledForegroundColor: color.withValues(alpha: 0.75));
    return SizedBox(
      width: 280,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(shared.line, style: TextStyle(color: color, fontSize: 15, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          ThemePreview(style),
          if (!mine)
            Wrap(
              alignment: WrapAlignment.end,
              children: [
                TextButton(
                  style: button,
                  onPressed: kept ? null : () => looks.add(theme, choose: false),
                  child: Text(kept ? 'In your themes' : 'Add to my themes'),
                ),
                TextButton(
                  style: button,
                  onPressed: here || chat == null ? null : () => kept ? looks.set(style, chat: chat) : looks.add(theme, chat: chat),
                  child: Text(here ? 'Used here' : 'Use here'),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
