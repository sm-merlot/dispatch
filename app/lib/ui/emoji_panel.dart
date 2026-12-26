import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../chat/state.dart';
import '../emoji/big.dart';
import '../emoji/emoji.dart';
import '../gifs/gifs.dart';
import 'emoji_picker.dart';
import 'gif_view.dart';
import 'stickers.dart';
import '../words/tr.dart';

enum _Tab { emojis, gifs, stickers }

enum EmojiPlace {
  closed,

  /// Under the text field, where the keyboard would be.
  open,

  /// The keyboard comes up in its place.
  leaving,
}

class EmojiPlaceNotifier extends Notifier<EmojiPlace> {
  @override
  EmojiPlace build() {
    // Each chat starts without.
    ref.watch(openChatProvider);
    return EmojiPlace.closed;
  }

  void open() => state = EmojiPlace.open;
  void close() => state = EmojiPlace.closed;
  void leave() => state = switch (defaultTargetPlatform) {
        TargetPlatform.android || TargetPlatform.iOS => EmojiPlace.leaving,
        _ => EmojiPlace.closed,
      };
}

final emojiPlaceProvider = NotifierProvider.autoDispose<EmojiPlaceNotifier, EmojiPlace>(EmojiPlaceNotifier.new);

/// The emojis in the place of the keyboard, and as high as that: so the text
/// field stays where it is when one makes way for the other.
class EmojiPanel extends ConsumerStatefulWidget {
  const EmojiPanel({super.key, required this.onPick, required this.onDelete, required this.onKeyboard, this.onHeld, this.onGif, this.onSticker});
  final void Function(String emoji) onPick;
  final VoidCallback onDelete, onKeyboard;

  /// Null where none can be sent.
  final void Function(Gif)? onGif;

  final void Function(Uint8List)? onSticker;

  /// One that is held grows, and this gets it.
  final void Function(BigEmoji)? onHeld;

  @override
  ConsumerState<EmojiPanel> createState() => _EmojiPanelState();
}

class _EmojiPanelState extends ConsumerState<EmojiPanel> with WidgetsBindingObserver {
  /// How high the keyboard was the last time.
  static double _keyboard = 300;

  double _inset = 0, _edge = 0;
  bool _searching = false;
  String _search = '';

  _Tab _tab = _Tab.emojis;

  /// The GIFs are those for these, or trending.
  String _gifWords = '';
  Timer? _gone, _still;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _measure();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _gone?.cancel();
    _still?.cancel();
    super.dispose();
  }

  void _measure() {
    final view = View.of(context);
    _inset = view.viewInsets.bottom / view.devicePixelRatio;
    _edge = view.viewPadding.bottom / view.devicePixelRatio;
  }

  @override
  void didChangeMetrics() {
    final before = _inset;
    _measure();
    if (_inset == before) return;
    // It comes in steps: it is as high as it gets when it has come to rest.
    _still?.cancel();
    if (_inset > before && _inset > 150) _still = Timer(const Duration(milliseconds: 120), _up);
    final place = ref.read(emojiPlaceProvider);
    if (place == EmojiPlace.closed) return;
    if (_inset > before && !_searching && place == EmojiPlace.open) {
      ref.read(emojiPlaceProvider.notifier).leave();
    }
    setState(() {});
  }

  /// The keyboard is there.
  void _up() {
    _keyboard = _inset;
    if (ref.read(emojiPlaceProvider) == EmojiPlace.leaving) ref.read(emojiPlaceProvider.notifier).close();
  }

  void _moved(EmojiPlace? _, EmojiPlace place) {
    _gone?.cancel();
    if (place == EmojiPlace.open) return;
    _searching = false;
    _search = '';
    // Trending is asked for only by who goes there.
    if (place == EmojiPlace.closed) {
      _tab = _Tab.emojis;
      _gifWords = '';
    }
    if (place == EmojiPlace.leaving) {
      // Should none come.
      _gone = Timer(const Duration(seconds: 1), () => ref.read(emojiPlaceProvider.notifier).close());
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(emojiPlaceProvider, _moved);
    if (ref.watch(emojiPlaceProvider) == EmojiPlace.closed) return const SizedBox(width: double.infinity);
    final full = min(max(220.0, _keyboard), max(220.0, MediaQuery.sizeOf(context).height * 0.5));
    // What the keyboard, or without it the edge of the screen, takes already.
    final room = full - max(_inset, _edge);
    // The bar at the top would take its scrolling for the chat's, and change its colour.
    return NotificationListener<Notification>(
      onNotification: (n) => n is ScrollNotification || n is ScrollMetricsNotification,
      child: TextFieldTapRegion(
        child: Material(
          color: Colors.transparent,
          child: _searching
              ? _tab == _Tab.gifs ? _findingGifs() : _finding()
              : SizedBox(
                  height: max(0.0, room),
                  child: ClipRect(
                    child: OverflowBox(
                      alignment: Alignment.topCenter,
                      minHeight: full - _edge,
                      maxHeight: full - _edge,
                      child: _page(gifs: widget.onGif != null && ref.watch(gifKeyProvider).isNotEmpty),
                    ),
                  ),
                ),
        ),
      ),
    );
  }

  Widget _page({required bool gifs}) {
    final scheme = Theme.of(context).colorScheme;
    Widget tab(String name, _Tab tab) => Semantics(
          button: true,
          selected: _tab == tab,
          child: InkWell(
            // The text field keeps the cursor.
            canRequestFocus: false,
            borderRadius: BorderRadius.circular(16),
            onTap: () => setState(() => _tab = tab),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              decoration: BoxDecoration(color: _tab == tab ? scheme.secondaryContainer : null, borderRadius: BorderRadius.circular(16)),
              child: Text(name,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(color: _tab == tab ? scheme.onSecondaryContainer : scheme.onSurfaceVariant)),
            ),
          ),
        );
    final keyboard = defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;
    final stickers = widget.onSticker != null;
    if (!gifs && !stickers && !keyboard) return _all();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
          child: Row(
            children: [
              SizedBox(
                width: 56,
                child: keyboard
                    ? Tooltip(
                        message: tr('Back to the keyboard'),
                        child: TextButton(
                          onPressed: widget.onKeyboard,
                          style: TextButton.styleFrom(padding: EdgeInsets.zero),
                          child: Text('ABC', semanticsLabel: tr('Back to the keyboard')),
                        ),
                      )
                    : null,
              ),
              Expanded(
                child: Center(
                  // With large letters they don't fit.
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      spacing: 8,
                      children: [
                        if (gifs || stickers) tab(tr('Emojis'), _Tab.emojis),
                        if (gifs) tab('GIFs', _Tab.gifs),
                        if (stickers) tab(tr('Stickers'), _Tab.stickers),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 56),
            ],
          ),
        ),
        Expanded(
          child: stickers && _tab == _Tab.stickers
              ? StickerPicker(onPick: widget.onSticker!)
              : gifs && _tab == _Tab.gifs
              ? GifPicker(
                  words: _gifWords,
                  onPick: widget.onGif!,
                  onSearch: () => setState(() => _searching = true),
                  onAll: () => setState(() => _gifWords = ''),
                )
              : _all(),
        ),
      ],
    );
  }

  /// Back from searching. The keyboard goes: without this the text field above
  /// would get the cursor, and bring it back.
  void _found() {
    if (defaultTargetPlatform != TargetPlatform.macOS) FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _searching = false;
      _search = '';
    });
  }

  /// Asked for with Enter only: there are 100 requests an hour for all.
  Widget _findingGifs() => Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(
          children: [
            IconButton(onPressed: _found, tooltip: tr('All GIFs'), icon: const Icon(Icons.arrow_back)),
            Expanded(
              child: TextField(
                autofocus: true,
                onSubmitted: (text) {
                  _gifWords = text.trim();
                  _found();
                },
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: tr('Search GIPHY'),
                  isDense: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(22)),
                ),
              ),
            ),
          ],
        ),
      );

  Widget _all() => EmojiList(
        onPick: widget.onPick,
        onHeld: widget.onHeld,
        leading: IconButton(
          onPressed: () => setState(() => _searching = true),
          tooltip: tr('Search emojis'),
          icon: const Icon(Icons.search),
        ),
        trailing: _Delete(widget.onDelete),
      );

  /// With the keyboard below it: a single row, so that the chat can be seen.
  Widget _finding() {
    final recent = ref.watch(recentEmojisProvider);
    final found = _search.trim().isEmpty ? recent : [for (final e in findEmojis(_search, recent: recent)) e.text];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 4),
        SizedBox(
          height: 48,
          child: found.isEmpty
              ? Center(child: Text(_search.trim().isEmpty ? '' : tr('No emojis match “{0}”.', [_search.trim()])))
              : ListView.builder(
                  scrollDirection: Axis.horizontal,
                  itemCount: found.length,
                  itemExtent: 48,
                  itemBuilder: (_, i) => EmojiButton(found[i], onPick: widget.onPick, onHeld: widget.onHeld),
                ),
        ),
        Row(
          children: [
            IconButton(
              onPressed: _found,
              tooltip: tr('All emojis'),
              icon: const Icon(Icons.arrow_back),
            ),
            Expanded(
              child: TextField(
                autofocus: true,
                onChanged: (text) => setState(() => _search = text),
                // The keyboard stays, for another one.
                onEditingComplete: () {
                  if (found.isNotEmpty) widget.onPick(found.first);
                },
                autocorrect: false,
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  hintText: tr('Search emojis'),
                  isDense: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(22)),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Held, it goes on.
class _Delete extends StatefulWidget {
  const _Delete(this.onDelete);
  final VoidCallback onDelete;

  @override
  State<_Delete> createState() => _DeleteState();
}

class _DeleteState extends State<_Delete> {
  Timer? _more;

  void _stop() => _more?.cancel();

  void _hold() {
    _stop();
    _more = Timer(const Duration(milliseconds: 450), () {
      _more = Timer.periodic(const Duration(milliseconds: 70), (_) => widget.onDelete());
    });
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
        onPointerDown: (_) => _hold(),
        onPointerUp: (_) => _stop(),
        onPointerCancel: (_) => _stop(),
        child: IconButton(
          onPressed: widget.onDelete,
          icon: Icon(Icons.backspace_outlined, semanticLabel: tr('Delete')),
        ),
      );
}
