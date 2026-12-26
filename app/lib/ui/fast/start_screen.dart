import 'package:flutter/material.dart';

import '../../chat/client.dart';
import '../../games/invite.dart';
import '../../games/room.dart';
import '../../games/table.dart';
import '../../words/tr.dart';
import 'arena.dart';
import 'room_screen.dart';

/// Where a fast game begins: who one is, and alone or with the others.
class StartScreen extends StatefulWidget {
  const StartScreen(this.kind, {super.key, required this.client, required this.chat, this.seed});
  final FastKind kind;
  final ChatClient client;
  final String chat;

  /// Only for tests: otherwise each time is another one.
  final int? seed;

  @override
  State<StartScreen> createState() => _StartScreenState();
}

class _StartScreenState extends State<StartScreen> with Sideways {
  late final Meeting _meeting = Meeting.of(widget.kind);
  late Guest _mine = _meeting.mine;
  int _round = 0;
  bool _on = false, _career = false;

  @override
  Widget build(BuildContext context) {
    if (_on) {
      return KeyedSubtree(
        key: ValueKey(_round),
        child: _meeting.alone(_mine, (widget.seed ?? Setup.newSeed()) + _round, onAgain: () => setState(() => _round++), onEnd: () => setState(() => _on = false)),
      );
    }
    if (_career) return _meeting.career!.$2(_mine, () => setState(() => _career = false));
    return Scaffold(
      appBar: AppBar(title: Text(widget.kind.title), toolbarHeight: 48, actions: [
        if (!widget.client.takesOptions(widget.chat) && widget.chat != widget.client.account)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton.tonalIcon(onPressed: () => inviteToPlay(context, widget.client, widget.chat, widget.kind), icon: const Icon(Icons.group), label: Text(tr('Together'))),
          ),
        if (_meeting.career case (final title, _)?)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton.tonalIcon(onPressed: () => setState(() => _career = true), icon: const Icon(Icons.emoji_events), label: Text(title)),
          ),
        Padding(padding: const EdgeInsets.only(right: 16), child: FilledButton(onPressed: () => setState(() => _on = true), child: Text(tr('Alone')))),
      ]),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Column(spacing: 14, children: [
              Text(_meeting.about, textAlign: TextAlign.center),
              _meeting.choices(context, _mine, (now) => setState(() => _mine = now)),
              ?_meeting.rulesView(context, 1, () => setState(() {})),
            ]),
          ),
        ),
      ),
    );
  }
}
