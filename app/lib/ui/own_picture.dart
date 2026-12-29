import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart' show XFile;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart' show ImagePicker, ImageSource;

import '../chat/client.dart';
import '../chat/store.dart' show Contact;
import '../xmpp/link.dart' show LinkError;
import 'emoji_picture.dart';
import 'picture_editor.dart';
import 'session_icon.dart';
import '../words/tr.dart';

/// Lets the user choose a picture.
final choosePictureProvider = Provider<Future<XFile?> Function()>((_) => () => ImagePicker().pickImage(source: ImageSource.gallery));

/// A picture as a small square: [part] of it, or the middle. Drawn anew, so nothing else in
/// the file, such as where it was taken, goes along.
Future<Uint8List> smallSquare(Uint8List bytes, {Rect? part, int size = 192}) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final image = (await codec.getNextFrame()).image;
  codec.dispose();
  final side = min(image.width, image.height).toDouble();
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawImageRect(
    image,
    part ?? Rect.fromLTWH((image.width - side) / 2, (image.height - side) / 2, side, side),
    Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble()),
    Paint()..filterQuality = FilterQuality.medium,
  );
  final drawing = recorder.endRecording();
  final small = await drawing.toImage(size, size);
  try {
    return (await small.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
  } finally {
    image.dispose();
    drawing.dispose();
    small.dispose();
  }
}

/// The picture of this account or a group, and buttons to change it.
class ChangePicture extends ConsumerStatefulWidget {
  const ChangePicture(this.person, {super.key, required this.client, required this.words, required this.onSet});
  final Contact person;
  final ChatClient client;
  final String words;

  /// With null it is taken away. May throw [LinkError].
  final Future<void> Function(Uint8List? png) onSet;

  @override
  ConsumerState<ChangePicture> createState() => _ChangePictureState();
}

class _ChangePictureState extends ConsumerState<ChangePicture> {
  bool _busy = false;

  Future<void> _set(Future<Uint8List?> Function() picture, {bool remove = false}) async {
    final messenger = ScaffoldMessenger.of(context);
    void say(String words) => messenger.showSnackBar(SnackBar(content: Text(words)));
    setState(() => _busy = true);
    try {
      final png = await picture();
      if (png != null || remove) await widget.onSet(png);
    } on LinkError {
      say(tr('Can\'t reach the chat server. Try again in a moment.'));
    } on Exception {
      say(tr('Can\'t read that picture.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.client,
        builder: (context, _) {
          final has = widget.client.picture(widget.person.address) != null;
          return Row(
            spacing: 16,
            children: [
              PersonIcon(widget.person, client: widget.client, size: 72),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(widget.words),
                    Wrap(
                      children: [
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () => _set(() async {
                                    final file = await ref.read(choosePictureProvider)();
                                    if (file == null) return null;
                                    final bytes = await file.readAsBytes();
                                    if (!context.mounted) return null;
                                    final part = await chooseSquare(context, bytes);
                                    return part == null ? null : smallSquare(bytes, part: part);
                                  }),
                          child: Text(_busy ? tr('One moment…') : has ? tr('Change') : tr('Choose a picture')),
                        ),
                        if (!_busy) TextButton(onPressed: () => _set(() => chooseEmojiPicture(context)), child: Text(tr('Use an emoji'))),
                        if (has && !_busy) TextButton(onPressed: () => _set(() async => null, remove: true), child: Text(tr('Remove'))),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      );
}
