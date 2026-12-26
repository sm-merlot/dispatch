import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../stickers/cut.dart';
import '../stickers/own.dart';
import 'pictures.dart';
import '../words/tr.dart';

/// Makes a sticker of a photo. Pops with true when it is to be sent: it is then
/// the first of the own ones.
class StickerPage extends ConsumerStatefulWidget {
  const StickerPage(this.picture, {super.key, required this.sends, this.find = findIn});
  final Uint8List picture;

  /// There is a chat to send it to.
  final bool sends;
  final Future<Found> Function(Uint8List) find;

  @override
  ConsumerState<StickerPage> createState() => _StickerPageState();
}

class _StickerPageState extends ConsumerState<StickerPage> {
  Found? _found;
  String? _problem;

  /// Each one by itself, to choose from.
  List<Uint8List> _each = const [];
  Set<int> _chosen = {};
  Uint8List? _sticker;

  @override
  void initState() {
    super.initState();
    unawaited(_find());
  }

  Future<void> _find() async {
    setState(() => _problem = null);
    try {
      final found = await widget.find(widget.picture);
      final each = found.masks.length < 2 ? const <Uint8List>[] : await Future.wait([for (var i = 0; i < found.masks.length; i++) found.sticker({i}, size: 160)]);
      if (!mounted) return;
      _found = found;
      _each = each;
      await _choose({for (var i = 0; i < found.masks.length; i++) i});
    } on CutError catch (e) {
      if (mounted) setState(() => _problem = e.message);
    }
  }

  Future<void> _choose(Set<int> chosen) async {
    setState(() => _chosen = chosen);
    final sticker = chosen.isEmpty ? null : await _found!.sticker(chosen);
    // Unless it was changed again meanwhile.
    if (mounted && identical(chosen, _chosen)) setState(() => _sticker = sticker);
  }

  Future<void> _keep({required bool send}) async {
    final navigator = Navigator.of(context);
    await ref.read(ownStickersProvider.notifier).use(_sticker!);
    navigator.pop(send);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sticker = _chosen.isEmpty ? null : _sticker;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Make a sticker'))),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            spacing: 16,
            children: [
              Expanded(
                child: Center(
                  child: _problem != null
                      ? Column(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 12,
                          children: [
                            Text(_problem!, textAlign: TextAlign.center),
                            TextButton(onPressed: _find, child: Text(tr('Try again'))),
                          ],
                        )
                      : _found == null
                          ? Column(mainAxisSize: MainAxisSize.min, spacing: 16, children: [CircularProgressIndicator(), Text(tr('Snip, snip…'))])
                          : sticker == null
                              ? Text(tr('Choose who should be on it.'))
                              : Image.memory(sticker, gaplessPlayback: true, semanticLabel: tr('The sticker')),
                ),
              ),
              if (_each.isNotEmpty) ...[
                Text(tr('Tap to add or leave out')),
                SizedBox(
                  height: 76,
                  child: ListView.separated(
                    shrinkWrap: true,
                    scrollDirection: Axis.horizontal,
                    itemCount: _each.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (_, i) {
                      final on = _chosen.contains(i);
                      return Semantics(
                        button: true,
                        selected: on,
                        label: tr('Number {0}', [i + 1]),
                        excludeSemantics: true,
                        child: Material(
                          color: on ? scheme.secondaryContainer : scheme.surfaceContainerHighest,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(width: 2, color: on ? scheme.primary : Colors.transparent)),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () => _choose(on ? ({..._chosen}..remove(i)) : {..._chosen, i}),
                            child: Padding(padding: const EdgeInsets.all(6), child: Opacity(opacity: on ? 1 : 0.45, child: Image.memory(_each[i], width: 64, height: 64))),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: 12,
                children: [
                  OutlinedButton(onPressed: sticker == null ? null : () => _keep(send: false), child: Text(tr('Keep'))),
                  if (widget.sends) FilledButton.icon(onPressed: sticker == null ? null : () => _keep(send: true), icon: const Icon(Icons.arrow_upward), label: Text(tr('Send'))),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The own stickers in the place of the keyboard. Tapped it is sent, held it can
/// be removed.
class StickerPicker extends ConsumerWidget {
  const StickerPicker({super.key, required this.onPick});
  final void Function(Uint8List) onPick;

  Future<void> _make(BuildContext context, WidgetRef ref) async {
    final navigator = Navigator.of(context);
    final photo = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (photo == null) return;
    final bytes = await photo.readAsBytes();
    if (!navigator.mounted) return;
    final send = await navigator.push(MaterialPageRoute<bool>(fullscreenDialog: true, builder: (_) => StickerPage(bytes, sends: true)));
    if (send ?? false) onPick(await (await ref.read(ownStickersProvider.future)).first.readAsBytes());
  }

  Future<void> _pick(WidgetRef ref, File sticker) async {
    final own = ref.read(ownStickersProvider.notifier);
    final bytes = await sticker.readAsBytes();
    onPick(bytes);
    await own.use(bytes);
  }

  Future<void> _remove(BuildContext context, WidgetRef ref, File sticker) async {
    unawaited(HapticFeedback.selectionClick());
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Remove this sticker?')),
        content: Image.file(sticker, height: 160),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(tr('Remove'))),
        ],
      ),
    );
    if (sure == true) await ref.read(ownStickersProvider.notifier).remove(sticker);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final own = ref.watch(ownStickersProvider).value ?? const [];
    final can = ref.watch(canCutProvider).value ?? false;
    if (own.isEmpty && !can) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            defaultTargetPlatform == TargetPlatform.android
                ? tr('Tap a sticker that somebody sent, to keep it here.')
                : tr('Tap a sticker that somebody sent, to keep it here. Making them needs iOS 17 or macOS 14.'),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return GridView(
      padding: const EdgeInsets.all(12),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 100, mainAxisSpacing: 8, crossAxisSpacing: 8),
      children: [
        if (can)
          Material(
            color: scheme.secondaryContainer,
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => _make(context, ref),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: 4,
                children: [
                  Icon(Icons.content_cut, color: scheme.onSecondaryContainer),
                  Text(tr('New'), style: TextStyle(color: scheme.onSecondaryContainer)),
                ],
              ),
            ),
          ),
        for (final (i, s) in own.indexed)
          InkWell(
            key: ValueKey(s.path),
            borderRadius: BorderRadius.circular(16),
            onTap: () => _pick(ref, s),
            onLongPress: () => _remove(context, ref, s),
            child: Image.file(s, cacheWidth: 300, semanticLabel: tr('Sticker {0}', [i + 1])),
          ),
      ],
    );
  }
}

/// In a chat, without a bubble. Tapped, it can be kept.
class StickerView extends ConsumerWidget {
  const StickerView(this.url, {super.key});
  final String url;

  Future<void> _open(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final bytes = await pictureBytes(ref, url);
      final own = ref.read(ownStickersProvider.notifier);
      final had = await own.has(bytes);
      if (!context.mounted) return;
      final keep = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          content: Image.memory(bytes, height: 260),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Close'))),
            if (!had) FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(tr('Add to my stickers'))),
          ],
        ),
      );
      if (keep ?? false) await own.use(bytes);
    } on Exception {
      messenger.showSnackBar(SnackBar(content: Text(tr('The sticker can\'t be fetched.'))));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => Semantics(
        button: true,
        label: tr('Sticker'),
        excludeSemantics: true,
        child: GestureDetector(
          onTap: () => _open(context, ref),
          child: SizedBox.square(dimension: 180, child: PictureView(url, fit: BoxFit.contain, bare: true)),
        ),
      );
}
