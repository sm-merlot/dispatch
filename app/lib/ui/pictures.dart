import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../chat/store.dart';
import '../games/game.dart' show GameMessage;
import '../games/invite.dart' show Invite;
import '../gifs/gifs.dart';
import '../omemo/files.dart';
import '../voice/voice.dart' show isPicture, isSticker;
import '../xmpp/message.dart' show Secrecy;
import 'chat_screen.dart' show textWithoutFiles;
import '../stickers/cut.dart';
import 'sealed_file.dart';
import 'stickers.dart';
import '../words/tr.dart';

export '../voice/voice.dart' show isPicture;

/// The messages, newest first, with those that are nothing but pictures sent
/// one after another as one row: an encrypted picture is always a message of
/// its own. With [games] those about games, from whoever, are one as well.
List<List<ChatMessage>> groupMessages(List<ChatMessage> messages, {DateTime? since, bool games = false}) {
  final rows = <List<ChatMessage>>[];
  for (final m in messages) {
    if (rows.lastOrNull case final row? when _together(row.last, m) || games && isOfGame(row.last) && isOfGame(m) && DateUtils.isSameDay(row.last.at.toLocal(), m.at.toLocal()) || isFromBefore(row.last, since) && isFromBefore(m, since)) {
      row.add(m);
    } else {
      rows.add([m]);
    }
  }
  return rows;
}

/// It can't be read here because it was written before this device had its
/// keys, at [since].
bool isFromBefore(ChatMessage m, DateTime? since) =>
    since != null && m.secrecy == Secrecy.unreadable && !m.retracted && m.at.isBefore(since);

/// Says that a game began or how it ended, or asks for a live one.
bool isOfGame(ChatMessage m) => !m.retracted && (GameMessage.parse(m.body) != null || Invite.parse(m.body) != null);

bool _only(ChatMessage m) =>
    m.urls.isNotEmpty &&
    m.urls.every(isPicture) &&
    !m.urls.any(isSticker) &&
    Gif.parse(m.body) == null &&
    !m.retracted &&
    m.delivery != Delivery.failed && // has a button of its own
    textWithoutFiles(m).isEmpty;

bool _together(ChatMessage newer, ChatMessage older) {
  final (a, b) = (newer.at.toLocal(), older.at.toLocal());
  return newer.mine == older.mine &&
      newer.sender == older.sender &&
      newer.secrecy == older.secrecy &&
      newer.quote == null && // an answer starts anew
      _only(newer) &&
      _only(older) &&
      a.day == b.day &&
      a.difference(b).inMinutes < 3;
}

/// One message in place of a row of them. What is done to it is done to the
/// newest.
ChatMessage merged(List<ChatMessage> row) {
  if (row.length == 1) return row.single;
  final m = row.first;
  final urls = [for (final m in row.reversed) ...m.urls];
  return ChatMessage(
    id: m.id,
    mine: m.mine,
    at: m.at,
    body: urls.join('\n'),
    urls: urls,
    delivery: Delivery.values[row.map((m) => m.delivery.index).reduce(min)],
    reactions: [for (final o in row.reversed) ...[...o.reactions, if (!identical(o, m)) ?o.myReaction]],
    myReaction: m.myReaction,
    quote: row.last.quote,
    secrecy: m.secrecy,
    sender: m.sender,
  );
}

/// Several pictures as one block. Tapping one shows it large.
class PictureGrid extends StatelessWidget {
  const PictureGrid(this.urls, {super.key});
  final List<String> urls;

  @override
  Widget build(BuildContext context) {
    const gap = 3.0;
    final more = urls.length - 4;
    Widget tile(int i, {double shape = 1}) => Expanded(
          child: AspectRatio(
            aspectRatio: shape,
            child: Semantics(
              button: true,
              label: tr('Picture {0} of {1}', [i + 1, urls.length]),
              excludeSemantics: true,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  PictureView(urls[i], fit: BoxFit.cover, width: 640),
                  if (i == 3 && more > 0)
                    ColoredBox(
                      color: Colors.black54,
                      child: Center(child: Text('+$more', style: const TextStyle(color: Colors.white, fontSize: 28))),
                    ),
                  Material(type: MaterialType.transparency, child: InkWell(onTap: () => showPictures(context, urls, i))),
                ],
              ),
            ),
          ),
        );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          width: 280,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: gap,
            children: [
              if (urls.length == 3) ...[
                Row(children: [tile(0, shape: 2)]),
                Row(spacing: gap, children: [tile(1), tile(2)]),
              ] else ...[
                Row(spacing: gap, children: [tile(0), tile(1)]),
                if (urls.length > 3) Row(spacing: gap, children: [tile(2), tile(3)]),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A picture from the web, or from an encrypted chat.
class PictureView extends ConsumerWidget {
  const PictureView(this.url, {super.key, required this.fit, this.width, this.bare = false});
  final String url;
  final BoxFit fit;

  /// To decode it no larger than this.
  final int? width;

  /// Nothing behind it while it is fetched.
  final bool bare;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final grey = bare ? const SizedBox.shrink() : ColoredBox(color: Theme.of(context).colorScheme.surfaceContainerHighest);
    Widget missing([VoidCallback? retry]) => Stack(fit: StackFit.expand, children: [
          grey,
          Center(
            child: retry == null
                ? const Icon(Icons.broken_image_outlined)
                : IconButton(onPressed: retry, tooltip: tr('Try again'), icon: const Icon(Icons.refresh)),
          ),
        ]);
    if (!isSealedFile(url)) {
      return Image.network(url, fit: fit, cacheWidth: width, errorBuilder: (_, _, _) => missing());
    }
    final bytes = ref.watch(sealedFileProvider(url));
    return switch (bytes) {
      AsyncData(:final value) => Image.memory(value, fit: fit, cacheWidth: width, errorBuilder: (_, _, _) => missing()),
      AsyncError() => missing(() => ref.invalidate(sealedFileProvider(url))),
      _ => Stack(fit: StackFit.expand, children: [
          grey,
          const Center(child: SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2))),
        ]),
    };
  }
}

/// A picture as it was sent. Throws [SealedFileError], or what kept it from
/// being fetched.
Future<Uint8List> pictureBytes(WidgetRef ref, String url) async {
  if (isSealedFile(url)) return ref.read(sealedFileProvider(url).future);
  final answer = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 30));
  if (answer.statusCode != 200) throw SealedFileError(tr('Couldn\'t load the picture.'));
  return answer.bodyBytes;
}

void showPictures(BuildContext context, List<String> urls, int first) => Navigator.of(context)
    .push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => PictureScreen(urls, first: first)));

/// Pictures over the whole screen: swipe through them, pinch to look closer.
class PictureScreen extends ConsumerStatefulWidget {
  const PictureScreen(this.urls, {super.key, this.first = 0});
  final List<String> urls;
  final int first;

  @override
  ConsumerState<PictureScreen> createState() => _PictureScreenState();
}

class _PictureScreenState extends ConsumerState<PictureScreen> {
  late final _pages = PageController(initialPage: widget.first);
  final _zoom = TransformationController();
  late int _at = widget.first;
  bool _close = false;
  int _fingers = 0;
  bool _sharing = false;

  @override
  void initState() {
    super.initState();
    _zoom.addListener(() {
      final close = _zoom.value.getMaxScaleOnAxis() > 1.01;
      if (close != _close) setState(() => _close = close);
    });
  }

  @override
  void dispose() {
    _pages.dispose();
    _zoom.dispose();
    super.dispose();
  }

  void _touch(int by) {
    final had = _fingers;
    _fingers = max(0, _fingers + by);
    if (had > 1 != _fingers > 1) setState(() {});
  }

  void _go(int by) {
    final to = _at + by;
    if (to < 0 || to >= widget.urls.length) return;
    unawaited(_pages.animateToPage(to, duration: const Duration(milliseconds: 200), curve: Curves.easeOut));
  }

  Future<void> _share(BuildContext button) => _with((url, bytes) async {
        if (button.mounted) await shareFile(button, Uri.parse(url).pathSegments.last, bytes);
      });

  Future<void> _sticker() => _with((_, bytes) async {
        if (mounted) await Navigator.of(context).push(MaterialPageRoute<bool>(fullscreenDialog: true, builder: (_) => StickerPage(bytes, sends: false)));
      });

  Future<void> _with(Future<void> Function(String url, Uint8List bytes) act) async {
    final url = widget.urls[_at];
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _sharing = true);
    try {
      await act(url, await pictureBytes(ref, url));
    } on Exception catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e is SealedFileError ? e.message : tr('Couldn\'t load the picture.'))));
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.urls.length;
    Widget arrow(int by, IconData icon, String label) => Align(
          alignment: by < 0 ? Alignment.centerLeft : Alignment.centerRight,
          child: IconButton(
            onPressed: () => _go(by),
            tooltip: label,
            color: Colors.white,
            style: IconButton.styleFrom(backgroundColor: Colors.black45),
            icon: Icon(icon),
          ),
        );
    // Where there is no finger to swipe with.
    final arrows = Theme.of(context).platform == TargetPlatform.macOS;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _go(-1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _go(1),
        const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.of(context).maybePop(),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
            title: count > 1 ? Text(tr('{0} of {1}', [_at + 1, count])) : null,
            actions: [
              if (ref.watch(canCutProvider).value ?? false)
                IconButton(
                  onPressed: _sharing ? null : _sticker,
                  tooltip: tr('Make a sticker'),
                  icon: const Icon(Icons.content_cut),
                ),
              Builder(
                builder: (context) => IconButton(
                  onPressed: _sharing ? null : () => _share(context),
                  tooltip: tr('Save or share'),
                  icon: const Icon(Icons.ios_share),
                ),
              ),
            ],
          ),
          body: Stack(
            children: [
              Listener(
                onPointerDown: (_) => _touch(1),
                onPointerUp: (_) => _touch(-1),
                onPointerCancel: (_) => _touch(-1),
                child: PageView.builder(
                  controller: _pages,
                  // Two fingers pinch, and looking closer one moves the picture.
                  physics: _close || _fingers > 1 ? const NeverScrollableScrollPhysics() : null,
                  itemCount: count,
                  onPageChanged: (i) => setState(() {
                    _at = i;
                    _zoom.value = Matrix4.identity();
                  }),
                  itemBuilder: (_, i) => InteractiveViewer(
                    transformationController: i == _at ? _zoom : null,
                    panEnabled: _close,
                    maxScale: 6,
                    child: SizedBox.expand(child: PictureView(widget.urls[i], fit: BoxFit.contain)),
                  ),
                ),
              ),
              if (arrows && _at > 0) arrow(-1, Icons.chevron_left, tr('Previous picture')),
              if (arrows && _at < count - 1) arrow(1, Icons.chevron_right, tr('Next picture')),
            ],
          ),
        ),
      ),
    );
  }
}
