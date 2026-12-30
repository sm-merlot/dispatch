import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import '../words/tr.dart';
import 'chat_screen.dart' show copyText;

/// What is looked for in a text. [words] is in lower case, [current] the
/// place, counted from 0, that the arrows are at.
typedef Find = ({String words, int? current});

/// Where [words] are in [text].
List<int> placesOf(String words, String text) {
  final lower = text.toLowerCase();
  // Lower case can be longer, in a few languages: then the places are off.
  if (words.isEmpty || lower.length != text.length) return const [];
  return [for (var at = lower.indexOf(words); at >= 0; at = lower.indexOf(words, at + words.length)) at];
}

/// Text that can be selected. What is looked for stands out, and comes into
/// view when the arrows get there.
class FoundText extends StatefulWidget {
  const FoundText(this.span, {super.key, this.style, this.find, this.linkIn});
  final TextSpan span;
  final TextStyle? style;
  final Find? find;

  /// The link that what is selected is in, if it is.
  final String? Function(TextSelection selected)? linkIn;

  @override
  State<FoundText> createState() => _FoundTextState();
}

class _FoundTextState extends State<FoundText> {
  List<int> get _places => switch (widget.find) {
        final f? => placesOf(f.words, widget.span.toPlainText(includeSemanticsLabels: false)),
        _ => const [],
      };

  @override
  void initState() {
    super.initState();
    _reveal();
  }

  @override
  void didUpdateWidget(FoundText old) {
    super.didUpdateWidget(old);
    if (old.find != widget.find) _reveal();
  }

  void _reveal() {
    if (widget.find?.current == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final (find, places) = (widget.find, _places);
      final nth = find?.current;
      if (nth == null || nth >= places.length) return;
      RenderEditable? text;
      void visit(RenderObject o) => o is RenderEditable ? text = o : o.visitChildren(visit);
      visit(context.findRenderObject()!);
      final box = text?.getRectForComposingRange(TextRange(start: places[nth], end: places[nth] + find!.words.length));
      if (box == null) return;
      // With some of what is around it.
      text!.showOnScreen(
          rect: Rect.fromLTRB(box.left - 40, box.top - 90, box.right + 40, box.bottom + 90),
          duration: const Duration(milliseconds: 200));
    });
  }

  @override
  Widget build(BuildContext context) {
    final places = _places;
    return SelectableText.rich(
      places.isEmpty ? widget.span : _marked(widget.span, places, widget.find!),
      style: widget.style,
      contextMenuBuilder: (_, text) {
        final link = widget.linkIn?.call(text.textEditingValue.selection);
        return AdaptiveTextSelectionToolbar.buttonItems(
          anchors: text.contextMenuAnchors,
          buttonItems: [
            if (link != null)
              ContextMenuButtonItem(
                label: tr('Copy link'),
                onPressed: () {
                  text.hideToolbar();
                  copyText(context, link);
                },
              ),
            ...text.contextMenuButtonItems,
          ],
        );
      },
    );
  }
}

/// [span] with the places coloured, whatever pieces its text is in.
TextSpan _marked(TextSpan span, List<int> places, Find find) {
  var offset = 0;
  TextSpan walk(TextSpan s) {
    final text = s.text ?? '';
    final start = offset, end = offset += text.length;
    final parts = <InlineSpan>[];
    var at = start;
    void add(int to, [TextStyle? style]) {
      if (to > at) parts.add(TextSpan(text: text.substring(at - start, to - start), style: style, recognizer: s.recognizer));
      if (to > at) at = to;
    }

    for (final (i, p) in places.indexed) {
      final (from, to) = (p.clamp(start, end), (p + find.words.length).clamp(start, end));
      if (from == to) continue;
      add(from);
      add(to, TextStyle(color: Colors.black, backgroundColor: i == find.current ? const Color(0xFFFF9800) : const Color(0xFFFFE082)));
    }
    if (parts.isNotEmpty) add(end);
    return TextSpan(
      text: parts.isEmpty ? s.text : null,
      style: s.style,
      recognizer: s.recognizer,
      children: [...parts, for (final c in s.children ?? const <InlineSpan>[]) c is TextSpan ? walk(c) : c],
    );
  }

  return walk(span);
}

/// The top of a chat while something is looked for in it.
class FindBar extends StatelessWidget implements PreferredSizeWidget {
  const FindBar({super.key, required this.text, required this.at, required this.of, required this.onChanged, required this.onOlder, required this.onNewer, required this.onClose});
  final TextEditingController text;

  /// Which one of how many, counted from 1.
  final int at, of;
  final VoidCallback onChanged, onClose;
  final VoidCallback? onOlder, onNewer;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) => AppBar(
        leading: BackButton(onPressed: onClose),
        titleSpacing: 0,
        title: TextField(
          controller: text,
          autofocus: true,
          autocorrect: false,
          textInputAction: TextInputAction.search,
          onChanged: (_) => onChanged(),
          // Keeps the keyboard, to go on to the next.
          onEditingComplete: () => onOlder?.call(),
          decoration: InputDecoration(hintText: tr('Search in this chat'), border: InputBorder.none),
        ),
        actions: [
          if (text.text.trim().length > 1)
            Semantics(liveRegion: true, child: Text(of == 0 ? tr('No results') : tr('{0} of {1}', [at, of]), style: Theme.of(context).textTheme.bodySmall)),
          IconButton(onPressed: onOlder, tooltip: tr('Older'), icon: const Icon(Icons.keyboard_arrow_up)),
          IconButton(onPressed: onNewer, tooltip: tr('Newer'), icon: const Icon(Icons.keyboard_arrow_down)),
        ],
      );
}
