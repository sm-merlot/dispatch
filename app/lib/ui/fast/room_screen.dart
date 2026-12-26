import 'dart:async';

import 'package:flutter/material.dart';

import '../../chat/client.dart';
import '../../games/brawl.dart' show Fighter;
import '../../games/invite.dart';
import '../../games/room.dart';
import '../../words/tr.dart';
import '../brawl/together.dart';
import '../football/together.dart';
import '../group_screen.dart' show nameOf;
import '../kitchen/together.dart';
import '../party/together.dart';
import 'arena.dart';
import 'nicknames.dart';

/// What a fast game brings to a [RoomScreen].
abstract class Meeting {
  /// What this user begins with, and what they choose there.
  Guest get mine;
  Widget choices(BuildContext context, Guest mine, void Function(Guest) onChange);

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

  /// Something longer than one game, for one person, and what it is called.
  (String, Widget Function(Guest mine, VoidCallback onEnd))? get career => null;

  /// Null when what the others say makes no sense.
  Widget? game(Room room, List<Guest> guests, List<String> names, Map<String, Object?> rules, int seed, {required VoidCallback onEnd});

  static Meeting of(FastKind kind) => switch (kind) { FastKind.dustUp => BrawlMeeting(), FastKind.kitchen => KitchenMeeting(), FastKind.football => FootballMeeting(), FastKind.party => PartyMeeting() };
}

/// Makes a room, invites the chat to it, and goes there.
Future<void> inviteToPlay(BuildContext context, ChatClient client, String chat, FastKind kind) {
  final room = Room.newName();
  client.sendAside(chat, Invite(kind, room).text());
  return Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => RoomScreen(client, chat, kind, room)));
}

/// Where people wait for each other, and between two games.
class RoomScreen extends StatefulWidget {
  const RoomScreen(this.client, this.chat, this.kind, this.name, {super.key, this.make});
  final ChatClient client;
  final String chat;
  final FastKind kind;
  final String name;

  /// Only for tests.
  final Room Function(Guest)? make;

  @override
  State<RoomScreen> createState() => _RoomScreenState();
}

class _RoomScreenState extends State<RoomScreen> with Sideways {
  late final Meeting _meeting = Meeting.of(widget.kind);
  late Guest _mine = _meeting.mine;
  Room? _room;
  bool _nowhere = false;
  Widget? _game;

  Guest get _about => {..._mine, 'nick': nicknames.of(Fighter.values.asNameMap()[_mine['as']] ?? Fighter.dot), 'who': widget.client.account, 'rules': widget.kind.rules};

  @override
  void initState() {
    super.initState();
    nicknames.addListener(_renamed);
    unawaited(_enter());
  }

  void _renamed() => _room?.tell(_about);

  Future<void> _enter() async {
    if (widget.make case final make?) return _use(make(_about));
    final server = await widget.client.mapServer();
    if (!mounted) return;
    server == null ? setState(() => _nowhere = true) : _use(Room(server, widget.name, _about));
  }

  void _use(Room room) {
    room
      ..onStart = _begin
      ..addListener(_changed);
    setState(() => _room = room);
  }

  void _changed() {
    if (!mounted) return;
    if (_room!.out != null || _room!.cut) _game = null;
    setState(() {});
  }

  void _begin(Object? how, int seed, int seats) {
    final room = _room!, guests = room.guests;
    if (!mounted || how is! Map<String, Object?> || guests.length != seats) return;
    final game = _meeting.game(room, guests, [for (final g in guests) _calledIn(g)], how, seed, onEnd: () {
      if (!mounted) return;
      // In the middle of it: out of the room too.
      if (room.playing) return Navigator.of(context).pop();
      setState(() => _game = null);
    });
    setState(() => _game = game == null ? null : KeyedSubtree(key: ValueKey(seed), child: game));
  }

  String _nameOf(Guest g) => switch (g['who']) { final String who when who.length < 200 => nameOf(widget.client, who), _ => '?' };

  /// In the game: by their nickname, if they have one there.
  String _calledIn(Guest g) => switch (Nicknames.tidied(g['nick'])) { '' => _nameOf(g), final nick => nick };

  @override
  void dispose() {
    nicknames.removeListener(_renamed);
    _room?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_game case final game?) return game;
    final room = _room, theme = Theme.of(context);
    final wrong = _nowhere
        ? tr('The game server can\'t be reached.')
        : switch (room?.out) {
            null => null,
            Out.full => tr('This room is full.'),
            Out.started => tr('They have begun already. Try again in a few minutes.'),
            Out.gone => tr('They went on without you.'),
            Out.unreachable => tr('The game server can\'t be reached.'),
          };
    final guests = room?.guests ?? const <Guest>[];
    final first = room?.me == 0, old = guests.where((g) => g['rules'] != widget.kind.rules).toList();
    final many = guests.length > _meeting.most, ready = guests.length > 1 && old.isEmpty && !many;
    return Scaffold(
      appBar: AppBar(title: Text(widget.kind.title), toolbarHeight: 48, actions: [
        if (first && wrong == null) Padding(padding: const EdgeInsets.only(right: 16), child: FilledButton(onPressed: ready ? () => room!.begin(_meeting.rules) : null, child: Text(tr('Go!')))),
      ]),
      body: SafeArea(
        child: Center(
          child: wrong != null
              ? Text(wrong, textAlign: TextAlign.center)
              : room == null || !room.here
                  ? const CircularProgressIndicator()
                  : SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      child: Column(
                        spacing: 14,
                        children: [
                          Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final (i, g) in guests.indexed) Chip(avatar: _meeting.sign(g, i), label: Text([_nameOf(g), if (Nicknames.tidied(g['nick']) case final nick when nick.isNotEmpty) '“$nick”'].join(' '))),
                            ],
                          ),
                          _meeting.choices(context, _mine, (now) {
                            setState(() => _mine = now);
                            room.tell(_about);
                          }),
                          if (first) ?_meeting.rulesView(context, guests.length, () => setState(() {})),
                          Text(
                            old.isNotEmpty
                                ? tr('Not the same version of the app: {0}', [old.map(_nameOf).join(', ')])
                                : many
                                    ? tr('Only {0} can play at the same time', [_meeting.most])
                                : guests.length < 2
                                    ? tr('Waiting for the others…')
                                    : first
                                        ? tr('Begin when all are here')
                                        : tr('{0} begins', [_nameOf(guests.first)]),
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyMedium,
                          ),
                        ],
                      ),
                    ),
        ),
      ),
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
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(invite.line, style: TextStyle(color: color, fontSize: 15, fontWeight: FontWeight.w600)),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: color),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => RoomScreen(client, chat, invite.kind, invite.room))),
            child: Text(tr('Join')),
          ),
        ],
      );
}
