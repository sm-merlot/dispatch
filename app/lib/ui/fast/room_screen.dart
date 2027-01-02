import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../calls/calls.dart';
import '../../calls/talk_media.dart';
import '../../chat/client.dart';
import '../../games/brawl.dart' show Fighter;
import '../../games/invite.dart';
import '../../games/result.dart';
import '../../games/room.dart';
import '../../games/talk.dart';
import '../../words/tr.dart';
import '../brawl/painter.dart' show FighterView, brawlColors;
import '../brawl/together.dart';
import '../football/together.dart';
import '../games/cabinet_screen.dart' show tellTrophies;
import '../group_screen.dart' show nameOf;
import '../kitchen/together.dart';
import '../party/together.dart';
import 'arena.dart';
import 'live.dart';
import 'nicknames.dart';
import 'setup.dart';
import 'sparks.dart' show botSign;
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

  /// Which one they are in, where there are teams.
  String? team(Guest guest) => null;

  /// A number for the colour they have in the game.
  int colour(Guest guest, int seat) => seat;

  /// Whether the computer can play along.
  bool get hasBots => true;

  /// What a new one begins with, next to [all] that are there, and what else can
  /// be chosen for it.
  Guest newBot(List<Guest> all) => const {};
  Widget? botOptions(Guest bot, void Function(Guest) onChange) => null;

  /// How it is to be played, for the one who begins.
  Map<String, Object?> get rules;
  Widget? rulesView(BuildContext context, int bots, VoidCallback onChange) => null;

  /// The server lets eight in.
  int get most => 8;

  /// With how many it can begin, bots included.
  int get least => 2;

  /// In a line or two, what it is about.
  String get about;

  Widget alone(Guest mine, int seed, {required VoidCallback onAgain, required VoidCallback onEnd});

  /// Something longer than one game, for one person.
  Career? get career => null;

  /// Null when what the others say makes no sense. The [names] are those of the
  /// [bots] too, after the [guests].
  Widget? game(Room room, List<Guest> guests, List<Guest> bots, List<String> names, Map<String, Object?> rules, int seed, {required void Function(Outcome) onOver, required VoidCallback onEnd});

  static Meeting of(FastKind kind) => switch (kind) { FastKind.dustUp => BrawlMeeting(), FastKind.kitchen => KitchenMeeting(), FastKind.football => FootballMeeting(), FastKind.party => PartyMeeting() };
}

/// For a room that nobody is in yet.
Invite newInvite(FastKind kind) => Invite(kind, Room.newName(), key: Room.newName());

/// Where people wait for each other, and between two games.
class RoomScreen extends ConsumerStatefulWidget {
  const RoomScreen(this.client, this.chat, this.invite, {super.key, this.opens = false, this.make, this.onResult});
  final ChatClient client;
  final String chat;
  final Invite invite;
  FastKind get kind => invite.kind;

  /// It is a new one, to which the chat is invited as soon as the user has
  /// chosen who they are.
  final bool opens;

  /// Only for tests.
  final Room Function(Guest)? make;
  final void Function(Result)? onResult;

  @override
  ConsumerState<RoomScreen> createState() => _RoomScreenState();
}

class _RoomScreenState extends ConsumerState<RoomScreen> with Sideways {
  late final Meeting _meeting = Meeting.of(widget.kind);
  late Guest _mine = _meeting.mine;

  /// Those of the computer. Who is first in the room chooses them, and says so
  /// to the others.
  List<Guest> _bots = const [];

  /// Which of them is being changed.
  int? _bot;
  bool _ready = false;

  /// Who could begin may have gone to make coffee: once everybody waits only for
  /// them, it begins by itself.
  Timer? _alone;
  static const _patience = 30;
  int _left = _patience;

  /// Whether it is asked who one is, and whether it has been.
  /// Who comes back into a game is who they were.
  late bool _asks = _meeting.asksWho && lastSeat.keyFor(widget.invite.room) == null, _asked = !_asks;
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

  /// That one is played by others.
  bool _watches = false;

  /// Null in a test, where there is nowhere else to be.
  Live? _live;
  bool _away = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _live = LiveScope.of(context);
    final away = _live?.away ?? false;
    if (away == _away) return;
    _away = away;
    sideways(!away);
    _room?.tell(_about);
  }

  /// All that is to be seen here can be told in the bar, too.
  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _live?.says(widget.invite.room, line: _wrong ?? [if (_game == null && (_room?.guests.length ?? 0) > 1) tr('{0} people in the room', [_room!.guests.length]), _how].join(' · '), playing: _game != null && (_room?.playing ?? false), over: _wrong != null, talk: _talk);
  }

  bool get _first => _room?.me == 0;
  Guest get _about => {..._mine, if (_ready) 'ready': true, if (_away) 'away': true, if (_first && _bots.isNotEmpty) 'bots': _bots, 'nick': nicknames.of(_who), 'who': widget.client.account, 'rules': widget.kind.rules};

  @override
  void initState() {
    super.initState();
    nicknames.addListener(_renamed);
    _life;
    _invited = _hasInvited();
    _calls = ref.read(callsProvider)?..addListener(_called);
    // Not while this is being built: the call is drawn around it.
    final calls = _calls, room = widget.invite.room;
    scheduleMicrotask(() => calls?.plays(room, true));
    if (widget.opens && _asks) return;
    scheduleMicrotask(_open);
  }

  void _open() {
    if (widget.opens) widget.client.sendAside(widget.chat, widget.invite.text());
    unawaited(_enter());
  }

  /// One microphone, one conversation.
  void _called() {
    if (_calls!.busy) _talk?.turnOff();
    if (mounted) setState(() {});
  }

  void _renamed() => _room?.tell(_about);

  Future<void> _enter() async {
    if (widget.make case final make?) return _use(make(_about));
    final server = await widget.client.mapServer();
    if (!mounted) return;
    server == null ? setState(() => _nowhere = true) : _use(Room(server, widget.invite.room, _about, key: lastSeat.keyFor(widget.invite.room)));
  }

  void _use(Room room) {
    unawaited(lastSeat.take(widget.invite.room, room.key));
    room
      ..onStart = _begin
      ..addListener(_changed);
    setState(() {
      _room = room;
      if (widget.invite.key case final key?) _talk = Talk(room, key, widget.client.account, media: ref.read(talkMediaProvider), relays: widget.client.relays)..onCall = _follow;
    });
  }

  /// The invitation is from this user.
  late final bool _invited;
  bool _hasInvited() => widget.opens || widget.client.store.aboutGames(widget.chat).any((m) => m.mine && Invite.parse(m.body)?.room == widget.invite.room);

  void _close() {
    _room?.close();
    widget.client.sendAside(widget.chat, Result.closes(widget.kind, widget.invite.room, widget.client.account).text());
    _live?.leave();
  }

  bool get _callable => _calls != null && !_calls!.busy && widget.client.canCall(widget.chat);

  /// What is said goes on in a call, also when the game is left. One microphone
  /// closes before the other one opens.
  Future<void> _toCall(Talk talk) async {
    final calls = _calls!, id = calls.going(widget.chat)?.id ?? const Uuid().v4();
    talk.becomes(id);
    await talk.closed;
    await calls.start(widget.chat, id: id);
  }

  void _follow(String id) {
    if (!_callable) return;
    final calls = _calls!, talk = _talk!..turnOff();
    unawaited(talk.closed.then((_) => calls.follow(widget.chat, id)));
  }

  /// They hear each other already.
  bool get _inCall => (_calls?.busy ?? false) && _calls!.call!.chat == widget.chat;

  /// The server may not know yet how to pass on what that needs.
  Talk? get _talks => _room?.passes ?? false ? _talk : null;

  void _changed() {
    if (!mounted) return;
    final room = _room!;
    if (room.out != null || room.cut) _game = null;
    if (room.here && !room.playing) _agree(room);
    setState(() {});
  }

  /// The bots are as the first one says, and what the others know of this one is
  /// how it is now.
  void _agree(Room room) {
    final said = room.guests.elementAtOrNull(room.me) ?? const {};
    if (!_first) {
      _bots = _botsIn(room.guests.first['bots']);
      _bot = null;
    } else {
      // People go first.
      final room = max(0, _meeting.most - _room!.guests.length);
      if (_bots.length > room) _bots = _bots.sublist(0, room);
      if ((_bot ?? 0) >= _bots.length) _bot = null;
    }
    if ((said['ready'] == true) != _ready || jsonEncode(said['bots'] ?? const []) != jsonEncode(_first ? _bots : const [])) room.tell(_about);
    _count(room);
  }

  /// Whether all is there that it takes.
  bool _able(Room room) {
    final people = room.guests.length;
    return people <= _meeting.most && people + _bots.length >= _meeting.least && (people > 1 || room.alone) && !_waits(room) && _old(room.guests).isEmpty;
  }

  static bool _waits(Room room) => room.guests.skip(1).any((g) => g['ready'] != true);

  void _start() {
    _rest();
    _room!.begin({..._meeting.rules, if (_bots.isNotEmpty) 'bots': _bots});
  }

  /// Begins to count, or not, for a room as it is now.
  void _count(Room room) {
    if (!_first || room.guests.length < 2 || !_able(room)) return _rest();
    _alone ??= Timer.periodic(const Duration(seconds: 1), (_) {
      _left--;
      if (_left <= 0) return _start();
      if (_left <= 10) setState(() {});
    });
  }

  void _rest() {
    _alone?.cancel();
    _alone = null;
    _left = _patience;
  }

  /// They are still there.
  void _touched() => setState(() => _left = _patience);

  Widget? _rules(BuildContext context) {
    if (_meeting case final KitchenMeeting kitchen) kitchen.stars = widget.client.kitchenStars(widget.chat);
    return _meeting.rulesView(context, _bots.length, _touched);
  }

  List<Guest> _botsIn(Object? said) => !_meeting.hasBots || said is! List<Object?> ? const [] : [for (final b in said.take(_meeting.most)) if (b is Guest) b];

  void _changeBots(List<Guest> now) {
    _touched();
    setState(() => _bots = now);
    if (_room case final room?) {
      room.tell(_about);
      _count(room);
    }
  }

  void _addBot() {
    final all = [...?_room?.guests, ..._bots], taken = {for (final g in all) g['as']};
    final free = [for (final f in Fighter.values) if (!taken.contains(f.name)) f];
    _changeBots([..._bots, {..._meeting.newBot(all), 'as': free[Random().nextInt(free.length)].name}]);
  }

  static Fighter _fighterOf(Guest g) => Fighter.values.asNameMap()[g['as']] ?? Fighter.dot;
  static String _botName(Guest b) => switch (Nicknames.tidied(b['nick'])) { '' => _fighterOf(b).title, final nick => nick };

  void _begin(Object? how, int seed, int seats) {
    final room = _room!, watches = room.me >= seats;
    if (!mounted || how is! Map<String, Object?> || room.guests.length < seats) return;
    final guests = room.guests.sublist(0, seats);
    final bots = _botsIn(how['bots']);
    if (guests.length + bots.length > _meeting.most) return;
    _rest();
    _ready = false;
    _bot = null;
    _watches = watches;
    // As it is in the room, also for who comes back.
    _bots = bots;
    if (!watches) _mine = {..._mine, for (final MapEntry(:key, :value) in guests[room.me].entries) if (_mine.containsKey(key)) key: value};
    final game = _meeting.game(room, guests, bots, [for (final g in guests) _calledIn(g), for (final b in bots) '$botSign${_botName(b)}'], how, seed, onOver: (o) => watches ? null : _played(room.me, guests, seed, o), onEnd: () {
      if (!mounted) return;
      // In the middle of it: out of the room too.
      if (room.playing) return _live?.leave();
      setState(() => _game = null);
    });
    setState(() => _game = game == null ? null : KeyedSubtree(key: ValueKey(seed), child: game));
  }

  /// All know how it ended, and one says it in the chat: the next one does when
  /// that did not happen, as with an older app.
  void _played(int me, List<Guest> guests, int seed, Outcome o) {
    final who = [for (final g in guests) '${g['who']}'];
    // Beating the computer isn't worth a word.
    if (who.length < 2) return;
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
      if (mounted) unawaited(tellTrophies(context, widget.client));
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
    _touched();
    setState(() => _mine = now);
    _room?.tell(_about);
  }

  void _chosen() {
    if (widget.opens && !_asked) _open();
    setState(() {
      _asks = false;
      _asked = true;
    });
  }

  @override
  void dispose() {
    // Not while the screen goes.
    if (_unsaid case final result?) {
      final client = widget.client, chat = widget.chat;
      scheduleMicrotask(() => client.sayResult(chat, result));
    }
    _saying?.cancel();
    _rest();
    nicknames.removeListener(_renamed);
    _life.dispose();
    final calls = _calls?..removeListener(_called), at = widget.invite.room;
    scheduleMicrotask(() => calls?.plays(at, false));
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

  Widget _guest(int seat, Guest g) {
    final t = _talks?.talkers.values.where((t) => t.who == g['who']).firstOrNull, own = seat == _room!.me && (_talks?.on ?? false);
    final muted = own ? _talks!.muted : t?.muted ?? false, loud = own ? _talks!.loud : t?.loud ?? false;
    final nick = Nicknames.tidied(g['nick']), who = _fighterOf(g);
    return _SeatCard(
      who,
      _meeting.colour(g, seat),
      name: seat != _room!.me && g['who'] == widget.client.account ? tr('Your other device') : _nameOf(g),
      below: [nick.isEmpty ? who.title : '“$nick”', ?_meeting.team(g)].join(' · '),
      // Who begins has nobody to tell.
      ready: seat == 0 || g['ready'] == true,
      away: g['away'] == true,
      talks: own || t != null ? Icon(muted ? Icons.mic_off : Icons.mic, size: 16, color: loud ? Colors.green : null) : null,
      onTap: seat == _room!.me ? () => setState(() => _asks = true) : null,
    );
  }

  Widget _botCard(int i, int seat) {
    final b = _bots[i];
    return _SeatCard(_fighterOf(b), _meeting.colour(b, seat), name: _botName(b), below: [tr('Bot'), ?_meeting.team(b)].join(' · '), ready: true, onTap: _first ? () => setState(() => _bot = i) : null);
  }

  /// Who a bot is, and what it is called.
  Widget _botPage(int i) {
    final bot = _bots[i], who = _fighterOf(bot), nick = Nicknames.tidied(bot['nick']);
    void change(Guest now) => _changeBots([..._bots]..[i] = now);
    return SetupPage(
      title: _botName(bot),
      onBack: () => setState(() => _bot = null),
      action: FilledButton(onPressed: () => setState(() => _bot = null), child: Text(tr('Done'))),
      child: FighterPage(
        who,
        (f) => change({...bot, 'as': f.name}),
        stats: _meeting.stats,
        bot: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
          ?_meeting.botOptions(bot, change),
          Wrap(spacing: 8, children: [
            TextButton.icon(
              icon: const Icon(Icons.sell_outlined, size: 16),
              label: Text(nick.isEmpty ? tr('Give {0} a nickname', [who.title]) : '“$nick”'),
              onPressed: () async {
                final name = await askNickname(context, who, nick);
                if (name != null && mounted && _bot == i) change({..._bots[i], 'nick': Nicknames.tidied(name)});
              },
            ),
            TextButton.icon(
              icon: const Icon(Icons.close, size: 16),
              label: Text(tr('Remove')),
              onPressed: () {
                _bot = null;
                _changeBots([..._bots]..removeAt(i));
              },
            ),
          ]),
        ]),
      ),
    );
  }

  /// Why there is nothing to play here.
  String? get _wrong => _nowhere
      ? tr('The game server can\'t be reached.')
      : switch (_room?.out) {
          null => null,
          Out.full => tr('This room is full.'),
          Out.started => tr('They\'ve already started. Try again in a few minutes.'),
          Out.gone => tr('The game went on without you.'),
          Out.closed => tr('This room was closed.'),
          Out.unreachable => tr('The game server can\'t be reached.'),
        };

  /// How it goes, for all.
  String get _how {
    final room = _room, guests = room?.guests ?? const <Guest>[], old = _old(guests);
    if (room == null || !room.here) return tr('Connecting…');
    if (_game != null) return room.playing ? _watches ? tr('You\'re watching') : tr('The game is on') : tr('The game is over');
    if (old.isNotEmpty) return tr('These players need to update the app: {0}', [old.map(_nameOf).join(', ')]);
    if (guests.length > _meeting.most) return tr('Up to {0} can play', [_meeting.most]);
    if (guests.length < 2) return tr('Waiting for the others…');
    if (_waits(room)) return tr('Waiting for everyone to be ready');
    return _first ? tr('Everyone\'s ready') : tr('Waiting for {0} to start', [_nameOf(guests.first)]);
  }

  @override
  Widget build(BuildContext context) => TalkScope(talk: _talks, nameOf: (who) => nameOf(widget.client, who), child: Builder(builder: _inside));

  Widget _inside(BuildContext context) {
    if (_game case final game?) return game;
    TalkScope.of(context);
    final room = _room, theme = Theme.of(context);
    final wrong = _wrong;
    final guests = room?.guests ?? const <Guest>[];
    final first = _first, all = guests.length + _bots.length;
    if (_asks && wrong == null) {
      return SetupPage(
        title: tr('Who are you?'),
        onBack: _asked ? _chosen : _live?.leave,
        action: FilledButton(onPressed: _chosen, child: Text(_asked ? tr('Done') : tr('Next'))),
        child: FighterPage(_who, (f) => _choose({..._mine, 'as': f.name}), stats: _meeting.stats),
      );
    }
    if (_bot case final i? when wrong == null && first && i < _bots.length) return _botPage(i);
    return SetupPage(
      title: widget.kind.title,
      onBack: wrong == null ? _live?.goAway : _live?.leave,
      onLeave: wrong == null ? _live?.leave : null,
      who: wrong == null ? WhoButton(_who, () => setState(() => _asks = true)) : null,
      action: wrong != null || room == null || !room.here
          ? null
          : first
              ? FilledButton(onPressed: _able(room) ? _start : null, child: Text(_left <= 10 ? '${tr('Go!')} $_left' : tr('Go!')))
              : _ReadyButton(_ready, () {
                  setState(() => _ready = !_ready);
                  room.tell(_about);
                }),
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
                      for (var i = 0; i < _bots.length; i++) _botCard(i, guests.length + i),
                      if (first && _meeting.hasBots && all < _meeting.most) _AddBot(_addBot),
                    ],
                  ),
                  Text(
                    _how,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium,
                  ),
                  if (guests.length < 2 && first) Text(tr('Just you? Play alone in your own chat, or under Your games'), textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
                  if (_talks case final talk? when !_inCall) TalkCard(talk, onCall: _callable ? () => unawaited(_toCall(talk)) : null),
                  if (first) ?_rules(context),
                  ?_meeting.options(context, _mine, _choose),
                  if (_invited) TextButton.icon(onPressed: _close, icon: const Icon(Icons.close), label: Text(tr('Close the room for everyone'))),
                ]),
    );
  }
}

/// Somebody in the room: who they are, and whether they are ready.
class _SeatCard extends StatelessWidget {
  const _SeatCard(this.who, this.colour, {required this.name, required this.below, required this.ready, this.away = false, this.talks, this.onTap});
  final Fighter who;
  final int colour;
  final String name, below;
  final bool ready;

  /// In their chats meanwhile.
  final bool away;
  final Widget? talks;

  /// To change it.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    return SizedBox(
      width: 210,
      height: 68,
      child: Material(
        color: scheme.surfaceContainerHigh,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: brawlColors[colour % brawlColors.length], width: 2)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 10, 4),
            child: Row(spacing: 8, children: [
              FighterView(who, colour, size: 48),
              Expanded(
                child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
                  Text(below, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall),
                ]),
              ),
              ?talks,
              if (away) Icon(Icons.forum_outlined, size: 18, color: scheme.outline, semanticLabel: tr('In their chats')),
              ready ? Icon(Icons.check_circle, size: 20, color: Colors.green, semanticLabel: tr('Ready')) : Icon(Icons.hourglass_empty, size: 20, color: scheme.outline, semanticLabel: tr('Not ready yet')),
            ]),
          ),
        ),
      ),
    );
  }
}

class _AddBot extends StatelessWidget {
  const _AddBot(this.onTap);
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 210,
        height: 68,
        child: OutlinedButton.icon(
          style: OutlinedButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
          onPressed: onTap,
          icon: const Icon(Icons.smart_toy_outlined),
          label: Text(tr('Add a bot')),
        ),
      );
}

class _ReadyButton extends StatelessWidget {
  const _ReadyButton(this.on, this.onTap);
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => on
      ? FilledButton.tonalIcon(onPressed: onTap, icon: const Icon(Icons.check_circle, color: Colors.green), label: Text(tr('Ready')))
      : FilledButton(onPressed: onTap, child: Text(tr('I\'m ready')));
}
