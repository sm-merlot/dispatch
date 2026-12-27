import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../calls/calls.dart';
import '../../calls/talk_media.dart';
import '../../chat/client.dart';
import '../../games/brawl.dart' show Fighter;
import '../../games/invite.dart';
import '../../games/result.dart';
import '../../games/room.dart';
import '../../games/talk.dart';
import '../../words/tr.dart';
import '../brawl/together.dart';
import '../football/together.dart';
import '../group_screen.dart' show nameOf;
import '../kitchen/together.dart';
import '../party/together.dart';
import 'arena.dart';
import 'nicknames.dart';
import 'setup.dart';
import 'talk_view.dart';

/// What it is called, what can be chosen before it, if anything, and where it is
/// played.
typedef Career = ({String title, String about, Widget Function(Guest mine, void Function(Guest) onChange)? options, Widget Function(Guest mine, VoidCallback onEnd) screen});

/// What a fast game brings to a [RoomScreen].
abstract class Meeting {
  /// What this user begins with, and what they choose there.
  Guest get mine;

  /// Whether it matters enough who one is to ask that first.
  bool get asksWho => true;
  Stats stats(Fighter f);

  /// What else each can choose for themselves.
  Widget? options(BuildContext context, Guest mine, void Function(Guest) onChange) => null;

  /// Beside the name of somebody in the room.
  Widget sign(Guest guest, int seat);

  /// How it is to be played, for the one who begins.
  Map<String, Object?> get rules;
  Widget? rulesView(BuildContext context, int people, VoidCallback onChange) => null;

  /// The server lets eight in.
  int get most => 8;

  /// In a line or two, what it is about.
  String get about;

  Widget alone(Guest mine, int seed, {required VoidCallback onAgain, required VoidCallback onEnd});

  /// Something longer than one game, for one person.
  Career? get career => null;

  /// Null when what the others say makes no sense.
  Widget? game(Room room, List<Guest> guests, List<String> names, Map<String, Object?> rules, int seed, {required void Function(Outcome) onOver, required VoidCallback onEnd});

  static Meeting of(FastKind kind) => switch (kind) { FastKind.dustUp => BrawlMeeting(), FastKind.kitchen => KitchenMeeting(), FastKind.football => FootballMeeting(), FastKind.party => PartyMeeting() };
}

/// Makes a room, invites the chat to it, and goes there, as who [mine] says.
Future<void> inviteToPlay(BuildContext context, ChatClient client, String chat, FastKind kind, {required Guest mine}) {
  final invite = Invite(kind, Room.newName(), key: Room.newName());
  client.sendAside(chat, invite.text());
  return Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => RoomScreen(client, chat, invite, mine: mine)));
}

/// Where people wait for each other, and between two games.
class RoomScreen extends ConsumerStatefulWidget {
  const RoomScreen(this.client, this.chat, this.invite, {super.key, this.mine, this.make, this.onResult});
  final ChatClient client;
  final String chat;
  final Invite invite;
  FastKind get kind => invite.kind;

  /// Null when that is still to be chosen.
  final Guest? mine;

  /// Only for tests.
  final Room Function(Guest)? make;
  final void Function(Result)? onResult;

  @override
  ConsumerState<RoomScreen> createState() => _RoomScreenState();
}

class _RoomScreenState extends ConsumerState<RoomScreen> with Sideways {
  late final Meeting _meeting = Meeting.of(widget.kind);
  late Guest _mine = widget.mine ?? _meeting.mine;

  /// Whether it is asked who one is, and whether it has been.
  late bool _asks = widget.mine == null && _meeting.asksWho, _asked = !_asks;
  Fighter get _who => Fighter.values.asNameMap()[_mine['as']] ?? Fighter.dot;
  Room? _room;

  /// Null when the invitation has no key for it.
  Talk? _talk;
  late final _life = AppLifecycleListener(onHide: () => _talk?.hidden(true), onShow: () => _talk?.hidden(false));
  Calls? _calls;
  bool _nowhere = false;
  Result? _unsaid;
  Timer? _saying;
  Widget? _game;

  Guest get _about => {..._mine, 'nick': nicknames.of(_who), 'who': widget.client.account, 'rules': widget.kind.rules};

  @override
  void initState() {
    super.initState();
    nicknames.addListener(_renamed);
    _life;
    _calls = ref.read(callsProvider)?..addListener(_called);
    unawaited(_enter());
  }

  /// One microphone, one conversation.
  void _called() {
    if (_calls!.busy) _talk?.turnOff();
  }

  void _renamed() => _room?.tell(_about);

  Future<void> _enter() async {
    if (widget.make case final make?) return _use(make(_about));
    final server = await widget.client.mapServer();
    if (!mounted) return;
    server == null ? setState(() => _nowhere = true) : _use(Room(server, widget.invite.room, _about));
  }

  void _use(Room room) {
    room
      ..onStart = _begin
      ..addListener(_changed);
    setState(() {
      _room = room;
      if (widget.invite.key case final key?) _talk = Talk(room, key, widget.client.account, media: ref.read(talkMediaProvider), relays: widget.client.relays);
    });
  }

  /// The server may not know yet how to pass on what that needs.
  Talk? get _talks => _room?.passes ?? false ? _talk : null;

  void _changed() {
    if (!mounted) return;
    if (_room!.out != null || _room!.cut) _game = null;
    setState(() {});
  }

  void _begin(Object? how, int seed, int seats) {
    final room = _room!, guests = room.guests;
    if (!mounted || how is! Map<String, Object?> || guests.length != seats) return;
    final game = _meeting.game(room, guests, [for (final g in guests) _calledIn(g)], how, seed, onOver: (o) => _played(room.me, guests, seed, o), onEnd: () {
      if (!mounted) return;
      // In the middle of it: out of the room too.
      if (room.playing) return Navigator.of(context).pop();
      setState(() => _game = null);
    });
    setState(() => _game = game == null ? null : KeyedSubtree(key: ValueKey(seed), child: game));
  }

  /// All know how it ended, and one says it in the chat: the next one does when
  /// that did not happen, as with an older app.
  void _played(int me, List<Guest> guests, int seed, Outcome o) {
    final who = [for (final g in guests) '${g['who']}'];
    if (who.any((w) => w.isEmpty || w.contains(RegExp(r'[\s,]')))) return;
    _say();
    _unsaid = Result(widget.kind, widget.invite.room, seed, who: who, won: o.won, points: o.points);
    me == 0 ? _say() : _saying = Timer(Duration(seconds: 4 * me), _say);
  }

  void _say() {
    _saying?.cancel();
    if (_unsaid case final result?) {
      widget.onResult?.call(result);
      widget.client.sayResult(widget.chat, result);
    }
    _unsaid = null;
  }

  String _nameOf(Guest g) => switch (g['who']) { final String who when who.length < 200 => nameOf(widget.client, who), _ => '?' };

  /// Who has to update the app: all but those with the newest rules.
  static List<Guest> _old(List<Guest> guests) {
    int rules(Guest g) => switch (g['rules']) { final int n => n, _ => 0 };
    final newest = guests.map(rules).fold(0, max);
    return [for (final g in guests) if (rules(g) < newest) g];
  }

  /// In the game: by their nickname, if they have one there.
  String _calledIn(Guest g) => switch (Nicknames.tidied(g['nick'])) { '' => _nameOf(g), final nick => nick };

  void _choose(Guest now) {
    setState(() => _mine = now);
    _room?.tell(_about);
  }

  void _chosen() => setState(() {
        _asks = false;
        _asked = true;
      });

  @override
  void dispose() {
    // Not while the screen goes.
    if (_unsaid case final result?) {
      final client = widget.client, chat = widget.chat;
      scheduleMicrotask(() => client.sayResult(chat, result));
    }
    _saying?.cancel();
    nicknames.removeListener(_renamed);
    _life.dispose();
    _calls?.removeListener(_called);
    final room = _room, talk = _talk;
    if (talk == null || talk.state == Talking.off) {
      talk?.dispose();
      room?.dispose();
    } else {
      // The others are to know at once.
      talk.dispose();
      unawaited(talk.said.whenComplete(room!.dispose));
    }
    super.dispose();
  }

  /// Who talks, beside their names.
  Widget _guest(int seat, Guest g) {
    final t = _talks?.talkers.values.where((t) => t.who == g['who']).firstOrNull, own = seat == _room!.me && (_talks?.on ?? false);
    final muted = own ? _talks!.muted : t?.muted ?? false, loud = own ? _talks!.loud : t?.loud ?? false;
    return Chip(
      avatar: _meeting.sign(g, seat),
      label: Row(mainAxisSize: MainAxisSize.min, spacing: 6, children: [
        Text([_nameOf(g), if (Nicknames.tidied(g['nick']) case final nick when nick.isNotEmpty) '“$nick”'].join(' ')),
        if (own || t != null) Icon(muted ? Icons.mic_off : Icons.mic, size: 16, color: loud ? Colors.green : null),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => TalkScope(talk: _talks, nameOf: (who) => nameOf(widget.client, who), child: Builder(builder: _inside));

  Widget _inside(BuildContext context) {
    if (_game case final game?) return game;
    TalkScope.of(context);
    final room = _room, theme = Theme.of(context);
    final wrong = _nowhere
        ? tr('The game server can\'t be reached.')
        : switch (room?.out) {
            null => null,
            Out.full => tr('This room is full.'),
            Out.started => tr('They\'ve already started. Try again in a few minutes.'),
            Out.gone => tr('The game went on without you.'),
            Out.unreachable => tr('The game server can\'t be reached.'),
          };
    final guests = room?.guests ?? const <Guest>[];
    final first = room?.me == 0, old = _old(guests);
    final many = guests.length > _meeting.most, ready = guests.length > 1 && old.isEmpty && !many;
    if (_asks && wrong == null) {
      return SetupPage(
        title: tr('Who are you?'),
        onBack: _asked ? _chosen : null,
        action: FilledButton(onPressed: _chosen, child: Text(_asked ? tr('Done') : tr('Next'))),
        child: FighterPage(_who, (f) => _choose({..._mine, 'as': f.name}), stats: _meeting.stats),
      );
    }
    return SetupPage(
      title: widget.kind.title,
      who: wrong == null ? WhoButton(_who, () => setState(() => _asks = true)) : null,
      action: first && wrong == null ? FilledButton(onPressed: ready ? () => room!.begin(_meeting.rules) : null, child: Text(tr('Go!'))) : null,
      child: wrong != null
          ? Center(child: Text(wrong, textAlign: TextAlign.center))
          : room == null || !room.here
              ? const Center(child: CircularProgressIndicator())
              : SetupList([
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final (i, g) in guests.indexed) _guest(i, g),
                    ],
                  ),
                  Text(
                    old.isNotEmpty
                        ? tr('These players need to update the app: {0}', [old.map(_nameOf).join(', ')])
                        : many
                            ? tr('Up to {0} can play', [_meeting.most])
                            : guests.length < 2
                                ? tr('Waiting for the others…')
                                : first
                                    ? tr('Start when everyone\'s here')
                                    : tr('Waiting for {0} to start', [_nameOf(guests.first)]),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium,
                  ),
                  if (_talks case final talk?) TalkCard(talk),
                  if (first) ?_meeting.rulesView(context, guests.length, () => setState(() {})),
                  ?_meeting.options(context, _mine, _choose),
                ]),
    );
  }
}

/// An invitation in the chat.
class InviteCard extends StatelessWidget {
  const InviteCard(this.invite, {super.key, required this.client, required this.chat, required this.color});
  final Invite invite;
  final ChatClient client;
  final String chat;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final tally = client.tallies(chat)[invite.room], style = TextStyle(color: color, fontSize: 15);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(tally == null ? invite.line : '${Invite.sign}${invite.kind.title}', style: style.copyWith(fontWeight: FontWeight.w600)),
        if (tally != null) ...[
          const SizedBox(height: 6),
          if (invite.kind == FastKind.kitchen)
            Text(tr('Best together: {0}', [tally.best]), style: style)
          else
            for (final (:who, :wins) in tally.wins)
              MergeSemantics(
                child: Row(mainAxisSize: MainAxisSize.min, spacing: 12, children: [
                  Flexible(child: Text(who == client.account ? tr('You') : nameOf(client, who), maxLines: 1, overflow: TextOverflow.ellipsis, style: style)),
                  Text('🏆 $wins', style: style.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
                ]),
              ),
          if (_last(tally.results.last) case final last?) Text(tr('Last game: {0}', [last]), style: style.copyWith(fontSize: 13)),
        ],
        TextButton(
          style: TextButton.styleFrom(foregroundColor: color),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => RoomScreen(client, chat, invite))),
          child: Text(tr('Join')),
        ),
      ],
    );
  }

  /// One's own goals first.
  String? _last(Result r) {
    switch (r.kind) {
      case FastKind.football when r.points.length == 2:
        final [a, b] = [...r.points]..sort();
        final seat = r.who.indexOf(client.account);
        return seat < 0 || r.won.contains(seat) ? '$b:$a' : '$a:$b';
      case FastKind.party when r.points.length >= r.who.length:
        return [for (final (i, w) in r.who.indexed) '${w == client.account ? tr('You') : nameOf(client, w)} ${r.points[i]}'].join(' · ');
      case FastKind.kitchen when r.points.isNotEmpty:
        return '${r.points.first}';
      case _:
        return r.won.isEmpty ? tr('A draw') : null;
    }
  }
}
