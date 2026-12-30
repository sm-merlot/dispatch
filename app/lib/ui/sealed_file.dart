import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart' show getSaveLocation;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../computer.dart';
import '../omemo/files.dart';
import 'pictures.dart';
import '../words/tr.dart';

/// Decrypted pictures, for as long as they are on a screen.
final sealedFileProvider = FutureProvider.autoDispose.family<Uint8List, String>((_, url) => fetchSealed(url),
    retry: (_, _) => null);

/// A file from an encrypted chat: a picture is shown, others are fetched when
/// tapped.
class SealedFileView extends ConsumerStatefulWidget {
  const SealedFileView(this.url, {super.key, required this.name, required this.picture});
  final String url;
  final String name;
  final bool picture;

  @override
  ConsumerState<SealedFileView> createState() => _SealedFileViewState();
}

class _SealedFileViewState extends ConsumerState<SealedFileView> {
  bool _fetching = false;

  /// The one before, until the next is there: a picture that is being made
  /// changes in place.
  Uint8List? _shown;

  @override
  Widget build(BuildContext context) {
    final picture = widget.picture ? ref.watch(sealedFileProvider(widget.url)) : null;
    if (picture?.value ?? (picture != null && !picture.hasError ? _shown : null) case final bytes?) {
      _shown = bytes;
      return Semantics(
        button: true,
        label: tr('Picture'),
        child: InkWell(
          onTap: () => showPictures(context, [widget.url], 0),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 320, minHeight: 48, minWidth: 48),
                child: Image.memory(bytes, cacheWidth: 1200, gaplessPlayback: true, errorBuilder: (_, _, _) => _row(null)),
              ),
            ),
          ),
        ),
      );
    }
    final error = picture?.error;
    return InkWell(
      onTap: picture != null
          ? (error == null ? null : () => ref.invalidate(sealedFileProvider(widget.url)))
          : (_fetching ? null : _save),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: _row(error is SealedFileError ? tr('{0} Tap to try again.', [error.message]) : null,
            busy: _fetching || picture != null && error == null),
      ),
    );
  }

  Widget _row(String? error, {bool busy = false}) => Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          busy
              ? const SizedBox.square(dimension: 24, child: Padding(padding: EdgeInsets.all(3), child: CircularProgressIndicator(strokeWidth: 2)))
              : const Icon(Icons.insert_drive_file_outlined),
          Flexible(child: Text(error ?? (widget.picture ? tr('Picture') : widget.name))),
        ],
      );

  Future<void> _save() async {
    setState(() => _fetching = true);
    await saveFile(context, widget.name, () => fetchSealed(widget.url));
    if (mounted) setState(() => _fetching = false);
  }
}

/// Saves what [fetch] brings: on a computer where the user wants it, elsewhere
/// with the device's own menu. Says so when it can't.
Future<void> saveFile(BuildContext context, String name, Future<Uint8List> Function() fetch) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final bytes = await fetch();
    if (!context.mounted) return;
    if (!onComputer) return await shareFile(context, name, bytes);
    // A Mac's share menu can't save a file, and Windows' often has nobody to share with.
    final where = await getSaveLocation(suggestedName: _safe(name));
    if (where != null) await File(where.path).writeAsBytes(bytes);
  } on FileSystemException {
    messenger.showSnackBar(SnackBar(content: Text(tr('The file can\'t be saved there.'))));
  } on SealedFileError catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
  }
}

/// To save it or open it elsewhere, with the device's own menu, which points at
/// [context] where it is a bubble.
Future<void> shareFile(BuildContext context, String name, Uint8List bytes) async {
  final box = context.mounted ? context.findRenderObject() as RenderBox? : null;
  final from = box == null || !box.hasSize ? null : box.localToGlobal(Offset.zero) & box.size;
  final folder = await (await getTemporaryDirectory()).createTemp('file');
  try {
    final file = File(p.join(folder.path, _safe(name)));
    await file.writeAsBytes(bytes);
    await SharePlus.instance.share(ShareParams(files: [XFile(file.path)], sharePositionOrigin: from));
  } finally {
    // Whoever got it has a copy by now, or is still copying.
    Timer(const Duration(minutes: 5), () => folder.delete(recursive: true).ignore());
  }
}

/// Whoever sent it picked the name.
String _safe(String name) {
  final s = p.basename(name).replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}_.\-+,()& ]', unicode: true), '_').replaceFirst(RegExp(r'^\.+'), '');
  return s.isEmpty ? 'file' : s;
}
