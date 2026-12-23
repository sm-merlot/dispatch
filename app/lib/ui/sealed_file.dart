import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../omemo/files.dart';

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

  @override
  Widget build(BuildContext context) {
    final picture = widget.picture ? ref.watch(sealedFileProvider(widget.url)) : null;
    if (picture?.value case final bytes?) {
      return Semantics(
        button: true,
        label: 'Picture',
        child: InkWell(
          onTap: () => _show(context, bytes),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 320, minHeight: 48, minWidth: 48),
                child: Image.memory(bytes, cacheWidth: 1200, errorBuilder: (_, _, _) => _row(null)),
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
        child: _row(error is SealedFileError ? '${error.message} Tap to try again.' : null,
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
          Flexible(child: Text(error ?? (widget.picture ? 'Picture' : widget.name))),
        ],
      );

  Future<void> _save() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _fetching = true);
    try {
      await _share(await fetchSealed(widget.url));
    } on SealedFileError catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _fetching = false);
    }
  }

  /// To save it or open it elsewhere, with the device's own menu.
  Future<void> _share(Uint8List bytes) async {
    final box = context.mounted ? context.findRenderObject() as RenderBox? : null;
    final from = box == null || !box.hasSize ? null : box.localToGlobal(Offset.zero) & box.size;
    final folder = await (await getTemporaryDirectory()).createTemp('file');
    try {
      final file = File(p.join(folder.path, _safe(widget.name)));
      await file.writeAsBytes(bytes);
      await SharePlus.instance.share(ShareParams(files: [XFile(file.path)], sharePositionOrigin: from));
    } finally {
      // Whoever got it has a copy by now, or is still copying.
      Timer(const Duration(minutes: 5), () => folder.delete(recursive: true).ignore());
    }
  }

  void _show(BuildContext context, Uint8List bytes) => Navigator.of(context).push(MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
            actions: [IconButton(onPressed: () => _share(bytes), tooltip: 'Save or share', icon: const Icon(Icons.ios_share))],
          ),
          body: Center(child: InteractiveViewer(maxScale: 6, child: Image.memory(bytes))),
        ),
      ));
}

/// Whoever sent it picked the name.
String _safe(String name) {
  final s = p.basename(name).replaceAll(RegExp(r'[^\w.\- ]'), '_').replaceFirst(RegExp(r'^\.+'), '');
  return s.isEmpty ? 'file' : s;
}
