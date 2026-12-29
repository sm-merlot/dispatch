import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../emoji/big.dart';
import '../emoji/data.dart';
import '../emoji/emoji.dart';
import 'big_emoji.dart';
import '../words/tr.dart';

/// Lets the user choose one. Null when they don't.
Future<String?> pickEmoji(BuildContext context) => showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 480),
      builder: (_) => const _Picker(),
    );

class _Picker extends ConsumerStatefulWidget {
  const _Picker();

  @override
  ConsumerState<_Picker> createState() => _PickerState();
}

class _PickerState extends ConsumerState<_Picker> {
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final searching = _search.trim().isNotEmpty;
    final found = searching ? findEmojis(_search, recent: ref.watch(recentEmojisProvider)) : const <Emoji>[];
    void pick(String emoji) => Navigator.pop(context, emoji);
    return Padding(
      // Above the keyboard.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.5,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                onChanged: (text) => setState(() => _search = text),
                onSubmitted: (_) {
                  if (found.isNotEmpty) pick(found.first.text);
                },
                autocorrect: false,
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  hintText: tr('Search emojis'),
                  isDense: true,
                  prefixIcon: const Icon(Icons.search),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ),
            Expanded(
              child: !searching
                  ? EmojiList(onPick: pick)
                  : found.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(tr('No emojis match “{0}”.', [_search.trim()]), textAlign: TextAlign.center),
                        )
                      : GridView.builder(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                          gridDelegate: EmojiList.grid,
                          itemCount: found.length,
                          itemBuilder: (_, i) => EmojiButton(found[i].text, onPick: pick),
                        ),
            ),
          ],
        ),
      ),
    );
  }
}

/// All of them, with the kinds in a row below to go to.
class EmojiList extends ConsumerStatefulWidget {
  const EmojiList({super.key, required this.onPick, this.onHeld, this.leading, this.trailing});
  final void Function(String emoji) onPick;
  final void Function(BigEmoji)? onHeld;

  /// At the ends of that row.
  final Widget? leading, trailing;

  static const _most = 52.0, _side = 12.0, _header = 36.0;
  static const grid = SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: _most);

  @override
  ConsumerState<EmojiList> createState() => _EmojiListState();
}

class _EmojiListState extends ConsumerState<EmojiList> {
  final _scroll = ScrollController();

  /// Those used last when this opened: they don't move under the finger.
  List<String>? _recent;

  static final _byCategory = [
    for (var i = 0; i < emojiCategories.length; i++) [for (final e in allEmojis) if (e.category == i) e.text],
  ];
  static const _icons = [
    Icons.emoji_emotions_outlined,
    Icons.emoji_people,
    Icons.pets_outlined,
    Icons.local_cafe_outlined,
    Icons.directions_car_outlined,
    Icons.sports_soccer,
    Icons.lightbulb_outline,
    Icons.emoji_symbols,
    Icons.flag_outlined,
  ];

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Read from the device, they come a moment later.
    final kept = ref.watch(recentEmojisProvider);
    final recent = (_recent?.isEmpty ?? true) ? _recent = kept : _recent!;
    final kinds = [
      if (recent.isNotEmpty) (tr('Recent'), Icons.schedule, recent),
      for (final (i, name) in emojiCategories.indexed) (tr(name), _icons[i], _byCategory[i]),
    ];
    return LayoutBuilder(builder: (context, box) {
      final width = box.maxWidth - 2 * EmojiList._side;
      final columns = max(1, (width / EmojiList._most).ceil());
      // Where each kind starts.
      final starts = <double>[];
      var y = 0.0;
      for (final (_, _, emojis) in kinds) {
        starts.add(y);
        y += EmojiList._header + (emojis.length / columns).ceil() * width / columns;
      }
      return Column(
        children: [
          Expanded(
            child: CustomScrollView(
              controller: _scroll,
              slivers: [
                for (final (name, _, emojis) in kinds) ...[
                  SliverToBoxAdapter(
                    child: Container(
                      height: EmojiList._header,
                      alignment: Alignment.bottomLeft,
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                      child: Semantics(
                        header: true,
                        child: Text(name, maxLines: 1, style: Theme.of(context).textTheme.titleSmall),
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: EmojiList._side),
                    sliver: SliverGrid.builder(
                      gridDelegate: EmojiList.grid,
                      itemCount: emojis.length,
                      itemBuilder: (_, i) => EmojiButton(emojis[i], onPick: widget.onPick, onHeld: widget.onHeld),
                    ),
                  ),
                ],
              ],
            ),
          ),
          Row(
            children: [
              ?widget.leading,
              Expanded(
                child: ListenableBuilder(
                  listenable: _scroll,
                  builder: (context, _) {
                    final at = _scroll.hasClients ? _scroll.offset + 1 : 0.0;
                    final now = max(0, starts.lastIndexWhere((y) => y <= at));
                    final scheme = Theme.of(context).colorScheme;
                    return Row(
                      children: [
                        for (final (i, (name, icon, _)) in kinds.indexed)
                          Expanded(
                            child: Semantics(
                              label: name,
                              button: true,
                              selected: i == now,
                              child: InkResponse(
                                canRequestFocus: false,
                                radius: 20,
                                onTap: () => _scroll.jumpTo(min(starts[i], _scroll.position.maxScrollExtent)),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 12),
                                  child: Icon(icon, size: 20, color: i == now ? scheme.primary : scheme.onSurfaceVariant),
                                ),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
              ?widget.trailing,
            ],
          ),
        ],
      );
    });
  }
}

/// With [onHeld], it grows while it is held, and that gets it.
class EmojiButton extends StatelessWidget {
  const EmojiButton(this.emoji, {super.key, required this.onPick, this.onHeld});
  final String emoji;
  final void Function(String emoji) onPick;
  final void Function(BigEmoji)? onHeld;

  @override
  Widget build(BuildContext context) {
    final onHeld = this.onHeld;
    final button = InkWell(
      // The text field keeps the cursor.
      canRequestFocus: false,
      borderRadius: BorderRadius.circular(8),
      onTap: () => onPick(emoji),
      child: Center(child: Text(emoji, style: const TextStyle(fontSize: 26), textScaler: TextScaler.noScaling)),
    );
    return Semantics(
      label: emojiName(emoji),
      button: true,
      excludeSemantics: true,
      onTap: () => onPick(emoji),
      onLongPress: onHeld == null ? null : () => onHeld(BigEmoji(emoji, 3)),
      child: onHeld == null ? button : HoldToGrow(emoji: emoji, onSend: onHeld, child: button),
    );
  }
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
  Widget build(BuildContext context) => Suggestions(
        rows: [for (final e in emojis) (icon: Text(e.text, style: const TextStyle(fontSize: 20)), words: ':${e.nameFor(typed)}:')],
        chosen: chosen,
        onPick: (i) => onPick(emojis[i]),
      );
}

/// A few things to choose from while typing.
class Suggestions extends StatelessWidget {
  const Suggestions({super.key, required this.rows, required this.chosen, required this.onPick});
  final List<({Widget icon, String words})> rows;
  final int chosen;
  final void Function(int) onPick;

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
            for (final (i, r) in rows.indexed)
              Semantics(
                button: true,
                selected: i == chosen,
                child: Material(
                  color: i == chosen ? scheme.secondaryContainer : Colors.transparent,
                  child: InkWell(
                    // The text field keeps the keyboard.
                    canRequestFocus: false,
                    onTap: () => onPick(i),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      child: Row(
                        children: [
                          r.icon,
                          const SizedBox(width: 12),
                          Expanded(child: Text(r.words, maxLines: 1, overflow: TextOverflow.ellipsis)),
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
