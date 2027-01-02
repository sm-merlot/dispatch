import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../chat/client.dart';
import '../../games/merge.dart' show Way;
import '../../words/tr.dart';
import '../forward_screen.dart';
import 'daily_screen.dart';
import 'merge_screen.dart';
import 'mines_screen.dart';
import 'result_picture.dart';
import 'snake_screen.dart';
import 'solitaire_screen.dart';
import 'sudoku_screen.dart';

/// The games for one alone. They need nobody and no connection; what is kept of
/// them stays on the device.
enum SoloKind {
  daily('Daily word'),
  mines('Minesweeper'),
  merge('2048'),
  snake('Snake'),
  solitaire('Solitaire'),
  sudoku('Sudoku');

  const SoloKind(this.english);
  final String english;
  String get title => this == merge ? english : tr(english);

  String get about => switch (this) {
        daily => tr('A new word each day, the same for everyone'),
        mines => tr('Clear the field without hitting a mine'),
        merge => tr('Slide equal tiles together, up to 2048'),
        snake => tr('Eat, grow, and don\'t bite yourself'),
        solitaire => tr('Sort all cards by suit, from the ace up'),
        sudoku => tr('A new one each day, or as many as you like'),
      };

  String get sign => switch (this) { daily => '📅', mines => '💣', merge => '🔢', snake => '🐍', solitaire => '🃏', sudoku => '🧩' };

  Widget screen(ChatClient client) => switch (this) {
        daily => DailyScreen(client: client),
        mines => MinesScreen(client: client),
        merge => MergeScreen(client: client),
        snake => SnakeScreen(client: client),
        solitaire => SolitaireScreen(client: client),
        sudoku => SudokuScreen(client: client),
      };
}

/// What is kept of the solo games.
abstract final class SoloStore {
  static Future<String?> text(String key) async => (await SharedPreferences.getInstance()).getString('solo $key');
  static Future<void> keep(String key, String? text) async {
    final prefs = await SharedPreferences.getInstance();
    text == null ? await prefs.remove('solo $key') : await prefs.setString('solo $key', text);
  }

  static Future<int?> best(String key) async => (await SharedPreferences.getInstance()).getInt('solo best $key');
  static Future<void> keepBest(String key, int value) async => (await SharedPreferences.getInstance()).setInt('solo best $key', value);
}

/// Sends [text] and [picture] to somebody the user chooses. [instead]: what the
/// text also says when the picture can't be sent.
Future<void> shareResult(BuildContext context, ChatClient client, String text, ResultPicture picture, {String instead = ''}) async {
  final messenger = ScaffoldMessenger.of(context), font = Theme.of(context).textTheme.bodyMedium?.fontFamily;
  final to = await choosePerson(context, client, tr('Send to'));
  if (to == null) return;
  messenger.showSnackBar(SnackBar(behavior: SnackBarBehavior.floating, content: Text(tr('Sending…'))));
  await client.sendResult(to.address, text, await picture.png(font), instead: instead);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(behavior: SnackBarBehavior.floating, content: Text(tr('Sent to {0}', [to.title]))));
}

/// The end of a game: what came of it, and what is next.
class SoloEnd extends StatelessWidget {
  const SoloEnd(this.words, {super.key, this.more = '', required this.onShare, this.onAgain});
  final String words, more;
  final VoidCallback onShare;
  final VoidCallback? onAgain;

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            Text(words, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge),
            if (more.isNotEmpty) Text(more, textAlign: TextAlign.center),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              children: [
                OutlinedButton.icon(onPressed: onShare, icon: const Icon(Icons.send_outlined, size: 18), label: Text(tr('Share'))),
                if (onAgain != null) FilledButton.icon(onPressed: onAgain, icon: const Icon(Icons.replay, size: 18), label: Text(tr('New game'))),
              ],
            ),
          ],
        ),
      );
}

/// Takes swipes and the arrow keys. A swipe counts while the finger is still
/// down. With [on] it can go on with another.
class Swipes extends StatefulWidget {
  const Swipes({super.key, required this.onWay, this.on = false, required this.child});
  final void Function(Way way) onWay;
  final bool on;
  final Widget child;

  @override
  State<Swipes> createState() => _SwipesState();
}

class _SwipesState extends State<Swipes> {
  static const _far = 24.0;
  Offset? _from;

  void _moved(Offset at) {
    final from = _from;
    if (from == null) return;
    final way = at - from;
    if (way.distance < _far) return;
    _from = widget.on ? at : null;
    widget.onWay(way.dx.abs() > way.dy.abs() ? (way.dx > 0 ? Way.right : Way.left) : (way.dy > 0 ? Way.down : Way.up));
  }

  KeyEventResult _key(FocusNode _, KeyEvent event) {
    final way = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowLeft => Way.left,
      LogicalKeyboardKey.arrowRight => Way.right,
      LogicalKeyboardKey.arrowUp => Way.up,
      LogicalKeyboardKey.arrowDown => Way.down,
      _ => null,
    };
    if (way == null) return KeyEventResult.ignored;
    if (event is KeyDownEvent) widget.onWay(way);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Focus(
        autofocus: true,
        onKeyEvent: _key,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (d) => _from = d.globalPosition,
          onPanUpdate: (d) => _moved(d.globalPosition),
          onPanEnd: (_) => _from = null,
          child: widget.child,
        ),
      );
}
