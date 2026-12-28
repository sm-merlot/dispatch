import 'package:flutter/material.dart';

import '../chat/client.dart';
import '../chat/picture_menu.dart' show PictureSide;
import '../chat/store.dart';
import '../words/tr.dart';
import 'pictures.dart' show PictureView;

/// Asks on which sides the picture in [message] is to become larger, and has
/// the bot do it.
Future<void> extendPicture(BuildContext context, ChatClient client, String chat, ChatMessage message) => showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (_) => ExtendSheet(client: client, chat: chat, message: message),
    );

class ExtendSheet extends StatefulWidget {
  const ExtendSheet({super.key, required this.client, required this.chat, required this.message});
  final ChatClient client;
  final String chat;
  final ChatMessage message;

  @override
  State<ExtendSheet> createState() => _ExtendSheetState();
}

class _ExtendSheetState extends State<ExtendSheet> {
  final _scene = TextEditingController();
  final _sides = {PictureSide.left, PictureSide.right};
  int _percent = 25;

  @override
  void dispose() {
    _scene.dispose();
    super.dispose();
  }

  void _send() {
    widget.client.extend(widget.chat, widget.message, _sides, _percent, _scene.text);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final url = widget.client.pictureIn(widget.message);
    double more(PictureSide side) => _sides.contains(side) ? _percent / 100 : 0;
    return Padding(
      // Above the keyboard.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            Semantics(header: true, child: Text(tr('Extend'), style: theme.textTheme.titleLarge)),
            if (url != null)
              Center(
                child: SizedBox(
                  height: 200,
                  child: FittedBox(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      color: theme.colorScheme.surfaceContainerHighest,
                      // The shape is only known to the picture: this is about how it grows.
                      padding: EdgeInsets.fromLTRB(
                          160 * more(PictureSide.left), 160 * more(PictureSide.top), 160 * more(PictureSide.right), 160 * more(PictureSide.bottom)),
                      child: SizedBox.square(dimension: 160, child: PictureView(url, fit: BoxFit.cover, width: 480)),
                    ),
                  ),
                ),
              ),
            Wrap(
              spacing: 8,
              children: [
                for (final side in PictureSide.values)
                  FilterChip(
                    label: Text(side.label),
                    selected: _sides.contains(side),
                    onSelected: (on) => setState(() => on ? _sides.add(side) : _sides.remove(side)),
                  ),
              ],
            ),
            Wrap(
              spacing: 8,
              children: [
                for (final n in [10, 25, 50, 100])
                  ChoiceChip(label: Text('+$n %'), selected: n == _percent, onSelected: (_) => setState(() => _percent = n)),
              ],
            ),
            TextField(
              controller: _scene,
              minLines: 1,
              maxLines: 4,
              decoration: InputDecoration(border: const OutlineInputBorder(), labelText: tr('What the whole picture shows (optional)')),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(onPressed: _sides.isEmpty ? null : _send, child: Text(tr('Extend'))),
            ),
          ],
        ),
      ),
    );
  }
}
