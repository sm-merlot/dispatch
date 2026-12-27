import 'dart:async';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../chat/client.dart';
import '../../games/computer.dart';
import '../../games/game.dart';
import '../../games/play.dart';
import '../../games/word_by_word.dart';
import '../../games/word_list.dart';

String _think(Thought thought) => computerMove(thought);

/// Finds the computer's move, away from what draws the screen.
final thinkProvider = Provider<Future<String> Function(Thought thought)>((_) => (thought) => compute(_think, thought));

/// Makes the computer's moves in [game] while it is open. Shows nothing.
class ComputerPlayer extends ConsumerStatefulWidget {
  const ComputerPlayer(this.game, {super.key, required this.client, required this.chat});
  final Game game;
  final ChatClient client;
  final String chat;

  @override
  ConsumerState<ComputerPlayer> createState() => _ComputerPlayerState();
}

class _ComputerPlayerState extends ConsumerState<ComputerPlayer> {
  bool _thinking = false;

  @override
  void initState() {
    super.initState();
    unawaited(_play());
  }

  @override
  void didUpdateWidget(ComputerPlayer old) {
    super.didUpdateWidget(old);
    unawaited(_play());
  }

  Game? get _now => widget.client.games(widget.chat)[widget.game.id];

  Future<void> _play() async {
    if (_thinking) return;
    _thinking = true;
    try {
      while (mounted) {
        final game = _now;
        if (game == null || !computerIsOn(game)) return;
        // One can see what happens.
        final wait = Future<void>.delayed(const Duration(milliseconds: 700));
        final round = game.table?.round;
        // Without it there is a shorter one.
        final words = round is! WordByWord ? null : await ref.read(wordListProvider(round.letters).future).then<WordList?>((l) => l, onError: (_) => null);
        if (!mounted) return;
        final move = await ref.read(thinkProvider)((position: game.position, round: round, seat: game.sideOf(Game.computer)!, level: game.level!, words: words));
        await wait;
        if (!mounted) return;
        // Something may have happened meanwhile, here or on another device.
        final now = _now;
        if (now == null || now.moves != game.moves || now.asides != game.asides) continue;
        widget.client.playGame(widget.chat, now, move, computer: true);
        // It isn't to try the same for ever.
        if (_now?.moves == now.moves) return;
      }
    } finally {
      _thinking = false;
    }
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
