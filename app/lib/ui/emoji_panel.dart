import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../chat/state.dart';
import '../emoji/big.dart';
import '../emoji/emoji.dart';
import 'emoji_picker.dart';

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
  const EmojiPanel({super.key, required this.onPick, required this.onDelete, this.onHeld});
  final void Function(String emoji) onPick;
  final VoidCallback onDelete;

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
    return TextFieldTapRegion(
      child: Material(
        color: Colors.transparent,
        child: _searching
            ? _finding()
            : SizedBox(
                height: max(0.0, room),
                child: ClipRect(
                  child: OverflowBox(
                    alignment: Alignment.topCenter,
                    minHeight: full - _edge,
                    maxHeight: full - _edge,
                    child: _all(),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _all() => EmojiList(
        onPick: widget.onPick,
        onHeld: widget.onHeld,
        leading: IconButton(
          onPressed: () => setState(() => _searching = true),
          tooltip: 'Search emojis',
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
              ? Center(child: Text(_search.trim().isEmpty ? '' : 'No emojis match “${_search.trim()}”.'))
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
              onPressed: () => setState(() {
                _searching = false;
                _search = '';
              }),
              tooltip: 'All emojis',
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
                  hintText: 'Search emojis',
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
          icon: const Icon(Icons.backspace_outlined, semanticLabel: 'Delete'),
        ),
      );
}
