import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../emoji/big.dart';
import '../emoji/data.dart';
import '../emoji/emoji.dart';
import 'big_emoji.dart';

/// Lets the user choose one. Null when they don't. With [onHeld], one that is
/// held grows, and that gets it.
Future<String?> pickEmoji(BuildContext context, {void Function(BigEmoji)? onHeld}) => showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 480),
      builder: (_) => _Picker(onHeld),
    );

class _Picker extends ConsumerStatefulWidget {
  const _Picker(this.onHeld);
  final void Function(BigEmoji)? onHeld;

  @override
  ConsumerState<_Picker> createState() => _PickerState();
}

class _PickerState extends ConsumerState<_Picker> {
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final recent = ref.watch(recentEmojisProvider);
    final searching = _search.trim().isNotEmpty;
    final found = searching ? findEmojis(_search, recent: recent) : const <Emoji>[];
    final size = MediaQuery.sizeOf(context);
    return Padding(
      // Above the keyboard.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: size.height * 0.5,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                onChanged: (text) => setState(() => _search = text),
                onSubmitted: (_) {
                  if (found.isNotEmpty) Navigator.pop(context, found.first.text);
                },
                autocorrect: false,
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  hintText: 'Search emojis',
                  isDense: true,
                  prefixIcon: const Icon(Icons.search),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ),
            if (widget.onHeld != null)
              Text('Hold one to send it big', style: Theme.of(context).textTheme.bodySmall),
            Expanded(
              child: CustomScrollView(
                slivers: [
                  if (searching) ...[
                    if (found.isEmpty)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text('No emojis match “${_search.trim()}”.', textAlign: TextAlign.center),
                        ),
                      ),
                    _grid(found),
                  ] else ...[
                    if (recent.isNotEmpty) ...[
                      _header('Recent'),
                      _grid([for (final e in recent) ?_byText[e]]),
                    ],
                    for (final (i, name) in emojiCategories.indexed) ...[_header(name), _grid(_byCategory[i]!)],
                  ],
                  const SliverToBoxAdapter(child: SizedBox(height: 16)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _held(BigEmoji emoji) {
    Navigator.pop(context);
    widget.onHeld!(emoji);
  }

  static final _byText = {for (final e in allEmojis) e.text: e};
  static final _byCategory = {
    for (var i = 0; i < emojiCategories.length; i++) i: [...allEmojis.where((e) => e.category == i)],
  };

  Widget _header(String text) => SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Semantics(header: true, child: Text(text, style: Theme.of(context).textTheme.titleSmall)),
        ),
      );

  Widget _holdable(String emoji, Widget child) =>
      widget.onHeld == null ? child : HoldToGrow(emoji: emoji, onSend: _held, child: child);

  Widget _grid(List<Emoji> emojis) => SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        sliver: SliverGrid.builder(
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 52),
          itemCount: emojis.length,
          itemBuilder: (context, i) => Semantics(
            label: emojis[i].description,
            button: true,
            excludeSemantics: true,
            onTap: () => Navigator.pop(context, emojis[i].text),
            onLongPress: widget.onHeld == null ? null : () => _held(BigEmoji(emojis[i].text, 3)),
            child: _holdable(
              emojis[i].text,
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => Navigator.pop(context, emojis[i].text),
                child: Center(child: Text(emojis[i].text, style: const TextStyle(fontSize: 26), textScaler: TextScaler.noScaling)),
              ),
            ),
          ),
        ),
      );
}

/// What `:letters` in a message can become, above the text field.
class EmojiSuggestions extends StatelessWidget {
  const EmojiSuggestions({super.key, required this.emojis, required this.typed, required this.chosen, required this.onPick});
  final List<Emoji> emojis;
  final String typed;

  /// The one Enter takes.
  final int chosen;
  final void Function(Emoji) onPick;

  static const most = 6;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(8, 4, 8, 6),
      clipBehavior: Clip.antiAlias,
      constraints: BoxConstraints(maxWidth: 420, maxHeight: MediaQuery.sizeOf(context).height * 0.3),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
        boxShadow: kElevationToShadow[4],
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, e) in emojis.indexed)
              Semantics(
                button: true,
                selected: i == chosen,
                child: Material(
                  color: i == chosen ? scheme.secondaryContainer : Colors.transparent,
                  child: InkWell(
                    // The text field keeps the keyboard.
                    canRequestFocus: false,
                    onTap: () => onPick(e),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      child: Row(
                        children: [
                          Text(e.text, style: const TextStyle(fontSize: 20)),
                          const SizedBox(width: 12),
                          Expanded(child: Text(':${e.nameFor(typed)}:', maxLines: 1, overflow: TextOverflow.ellipsis)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
