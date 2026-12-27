import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../chat/shared_theme.dart';
import '../chat/state.dart';
import 'looks.dart';
import 'theme.dart';
import '../words/tr.dart';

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
    final button = TextButton.styleFrom(foregroundColor: color, disabledForegroundColor: color.withValues(alpha: 0.75));
    return SizedBox(
      width: 280,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(shared.line, style: TextStyle(color: color, fontSize: 15, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          _Sample(style),
          if (!mine)
            Wrap(
              alignment: WrapAlignment.end,
              children: [
                TextButton(
                  style: button,
                  onPressed: kept ? null : () => looks.add((name: ChosenLook.freeName(chosen?.own ?? const [], shared.name), style: style), choose: false),
                  child: Text(kept ? tr('In your themes') : tr('Add to my themes')),
                ),
                TextButton(
                  style: button,
                  onPressed: here || chat == null ? null : () => looks.set(style, chat: chat),
                  child: Text(here ? tr('Used here') : tr('Use here')),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// The colours, letters and background of a theme, like a card of paint
/// samples. Not a small chat: among messages that looks like somebody else's.
class _Sample extends StatelessWidget {
  const _Sample(this.style);
  final Style style;

  @override
  Widget build(BuildContext context) => Theme(
        data: appTheme(style, Theme.of(context).brightness),
        child: Builder(builder: (context) {
          final scheme = Theme.of(context).colorScheme, chat = ChatLook.of(context);
          Widget letters({required bool mine}) => Container(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                decoration: chat.bubble(mine: mine, last: true),
                child: Text('Aa', style: chat.text(chat.ink(mine: mine)).copyWith(fontSize: 24)),
              );
          return ExcludeSemantics(
            child: Material(
              color: scheme.surface,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: scheme.outlineVariant)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ChatBackground(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 28),
                      child: Row(mainAxisAlignment: MainAxisAlignment.center, spacing: 20, children: [letters(mine: false), letters(mine: true)]),
                    ),
                  ),
                  SizedBox(
                    height: 20,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final color in [scheme.primary, scheme.primaryContainer, scheme.secondaryContainer, scheme.tertiary, scheme.surfaceContainer]) Expanded(child: ColoredBox(color: color)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
      );
}
