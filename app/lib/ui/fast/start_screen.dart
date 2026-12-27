import 'package:flutter/material.dart';

import '../../chat/client.dart';
import '../../games/brawl.dart' show Fighter;
import '../../games/invite.dart';
import '../../games/room.dart';
import '../../games/table.dart';
import '../../words/tr.dart';
import 'arena.dart';
import 'room_screen.dart';
import 'setup.dart';

enum _Page { who, mode, options }

/// Where a fast game begins, one question after the other: who one is, alone or
/// with the others, and what else there is to choose.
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

  /// Whether the career was chosen, and somebody else is, from a later page.
  bool _long = false, _changing = false;
  late _Page _page = _meeting.asksWho ? _Page.who : _afterWho;
  Fighter get _who => Fighter.values.asNameMap()[_mine['as']] ?? Fighter.dot;

  bool get _company => !widget.client.takesOptions(widget.chat) && widget.chat != widget.client.account;

  /// With only one way to play there is nothing to ask.
  _Page get _afterWho => _company || _meeting.career != null ? _Page.mode : _Page.options;

  /// Null on the first.
  _Page? get _before => switch (_page) {
        _Page.options when _afterWho == _Page.mode => _Page.mode,
        _Page.who => null,
        _ => _meeting.asksWho ? _Page.who : null,
      };

  void _choose(Guest now) => setState(() => _mine = now);

  @override
  Widget build(BuildContext context) {
    if (_on) {
      return KeyedSubtree(
        key: ValueKey(_round),
        child: _meeting.alone(_mine, (widget.seed ?? Setup.newSeed()) + _round, onAgain: () => setState(() => _round++), onEnd: () => setState(() => _on = false)),
      );
    }
    final career = _meeting.career;
    if (_career) {
      return career!.screen(
        _mine,
        () => setState(() {
          _career = false;
          _page = _Page.mode;
        }),
      );
    }
    final before = _before, onBack = before == null ? null : () => setState(() => _page = before);
    if (_changing || _page == _Page.who) {
      return SetupPage(
        title: tr('Who are you?'),
        onBack: _changing ? () => setState(() => _changing = false) : null,
        action: FilledButton(onPressed: () => setState(() => _changing ? _changing = false : _page = _afterWho), child: Text(_changing ? tr('Done') : tr('Next'))),
        child: FighterPage(_who, (f) => _choose({..._mine, 'as': f.name}), stats: _meeting.stats),
      );
    }
    final who = WhoButton(_who, () => setState(() => _changing = true));
    if (_page == _Page.mode) {
      return SetupPage(
        title: tr('How do you want to play?'),
        onBack: onBack,
        who: who,
        child: ModeList([
          ModeCard(Icons.person, tr('Alone'), widget.kind == FastKind.kitchen ? tr('On your own') : tr('Against the computer'), () => setState(() {
                _long = false;
                _page = _Page.options;
              })),
          if (_company) ModeCard(Icons.group, tr('Together'), tr('Invite this chat to a game'), () => inviteToPlay(context, widget.client, widget.chat, widget.kind, mine: _mine)),
          if (career != null)
            ModeCard(Icons.emoji_events, career.title, career.about, () => setState(() {
                  _long = true;
                  career.options == null ? _career = true : _page = _Page.options;
                })),
        ]),
      );
    }
    return SetupPage(
      title: _long ? career!.title : widget.kind.title,
      onBack: onBack,
      who: who,
      action: FilledButton(onPressed: () => setState(() => _long ? _career = true : _on = true), child: Text(tr('Go!'))),
      child: SetupList([
        if (_long) ?career!.options?.call(_mine, _choose) else ...[
          ?_meeting.rulesView(context, 1, () => setState(() {})),
          ?_meeting.options(context, _mine, _choose),
          Text(_meeting.about, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
        ],
      ]),
    );
  }
}
