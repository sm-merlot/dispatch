import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../gifs/gifs.dart';
import 'pictures.dart';
import '../words/tr.dart';

/// The GIFs found for some words, or those trending, in rows as wide as this.
class GifPicker extends ConsumerWidget {
  const GifPicker({super.key, required this.words, required this.onPick, required this.onSearch, required this.onAll});
  final String words;
  final void Function(Gif) onPick;
  final VoidCallback onSearch;

  /// Back to those trending.
  final VoidCallback onAll;

  static const _gap = 4.0, _side = 8.0, _height = 96.0;

  /// In their order, as many beside each other as fit at about [_height].
  static List<List<Gif>> _rows(List<Gif> gifs, double width) {
    final rows = <List<Gif>>[];
    var wide = double.infinity;
    for (final g in gifs) {
      if (wide >= width) {
        rows.add([]);
        wide = 0;
      }
      rows.last.add(g);
      wide += g.shape * _height + _gap;
    }
    return rows;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final found = ref.watch(gifsProvider(words));
    return Column(
      children: [
        Expanded(
          child: switch (found) {
            AsyncData(value: []) => Center(child: Text(words.isEmpty ? tr('No GIFs.') : tr('No GIFs for “{0}”.', [words]))),
            AsyncData(:final value) => LayoutBuilder(builder: (context, box) {
                final width = box.maxWidth - 2 * _side;
                final rows = _rows(value, width);
                return NotificationListener<ScrollNotification>(
                  onNotification: (n) {
                    if (n.metrics.extentAfter < 200) ref.read(gifsProvider(words).notifier).more();
                    return false;
                  },
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(_side, _side, _side, 0),
                    itemCount: rows.length,
                    itemBuilder: (_, i) {
                      final row = rows[i];
                      final shapes = row.fold(0.0, (sum, g) => sum + g.shape);
                      final height = (width - (row.length - 1) * _gap) / shapes;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: _gap),
                        child: SizedBox(
                          // The last one may not be full.
                          height: height.clamp(0, _height * 1.5),
                          child: Row(
                            spacing: _gap,
                            children: [
                              for (final g in row)
                                Flexible(
                                  flex: (g.shape * 1000).round(),
                                  child: _Tile(g, onPick: () => onPick(g)),
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                );
              }),
            AsyncError(:final error) => Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(error is GifError ? error.message : tr('Can\'t show GIFs.'), textAlign: TextAlign.center),
                    TextButton(onPressed: () => ref.invalidate(gifsProvider(words)), child: Text(tr('Try again'))),
                  ],
                ),
              ),
            _ => const Center(child: CircularProgressIndicator()),
          },
        ),
        Row(
          children: [
            if (words.isNotEmpty) IconButton(onPressed: onAll, tooltip: tr('Trending'), icon: const Icon(Icons.arrow_back)),
            Expanded(
              child: TextButton.icon(
                onPressed: onSearch,
                style: TextButton.styleFrom(alignment: Alignment.centerLeft, foregroundColor: muted),
                icon: const Icon(Icons.search),
                label: Text(words.isEmpty ? tr('Search GIPHY') : words, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(tr('Powered by GIPHY'), style: theme.textTheme.labelMedium?.copyWith(color: muted, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ],
    );
  }
}

/// Tapped it is sent, held it is shown larger until it is let go.
class _Tile extends StatefulWidget {
  const _Tile(this.gif, {required this.onPick});
  final Gif gif;
  final VoidCallback onPick;

  @override
  State<_Tile> createState() => _TileState();
}

class _TileState extends State<_Tile> {
  OverlayEntry? _large;

  void _show(LongPressStartDetails _) {
    HapticFeedback.selectionClick();
    final gif = widget.gif;
    Overlay.of(context, rootOverlay: true).insert(_large = OverlayEntry(
      builder: (_) => IgnorePointer(
        child: ColoredBox(
          color: Colors.black54,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420, maxHeight: 420),
                child: AspectRatio(
                  aspectRatio: gif.shape,
                  child: ClipRRect(borderRadius: BorderRadius.circular(12), child: PictureView(gif.small, fit: BoxFit.cover)),
                ),
              ),
            ),
          ),
        ),
      ),
    ));
  }

  void _hide() {
    _large?.remove();
    _large = null;
  }

  @override
  void dispose() {
    _hide();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: widget.gif.title,
        excludeSemantics: true,
        onTap: widget.onPick,
        child: GestureDetector(
          onTap: widget.onPick,
          onLongPressStart: _show,
          onLongPressEnd: (_) => _hide(),
          onLongPressCancel: _hide,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox.expand(
              child: ColoredBox(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                child: PictureView(widget.gif.small, fit: BoxFit.cover),
              ),
            ),
          ),
        ),
      );
}

/// In a chat. Always as high, so that nothing moves once it is there.
class GifView extends StatelessWidget {
  const GifView(this.url, {super.key});
  final String url;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Semantics(
          button: true,
          label: 'GIF',
          excludeSemantics: true,
          child: GestureDetector(
            onTap: () => showPictures(context, [url], 0),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                height: 200,
                child: ConstrainedBox(constraints: const BoxConstraints(minWidth: 120, maxWidth: 280), child: PictureView(url, fit: BoxFit.contain)),
              ),
            ),
          ),
        ),
      );
}
