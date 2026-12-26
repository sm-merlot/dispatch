import 'dart:math';

import 'package:flutter/material.dart';

import '../../games/rent.dart';
import '../../words/tr.dart';

/// One look for each player: a colour, and a shape for who can't tell those
/// apart.
Color rentColor(int seat) => const [Color(0xffd9482b), Color(0xff0c8577), Color(0xffb87400), Color(0xff7446c4), Color(0xff2f6fd0), Color(0xffc2337f)][seat % 6];

const _groups = [Color(0xff9c6b4f), Color(0xff56b4d3), Color(0xffe07fb0), Color(0xffee9a3a), Color(0xff6aa84f), Color(0xff5b5bd6)];

/// With a thin space, where no line ends.
String chestnuts(int n) => '🌰\u202F$n';

String squareName(int square) => tr(RentDay.squares[square].english);

String chanceText(Chance card) => switch (card) {
      Chance.inheritance => tr('A distant aunt left you her piggy bank: {0}', [chestnuts(100)]),
      Chance.contest => tr('Second place in the pie contest: {0}', [chestnuts(50)]),
      Chance.sofa => tr('You find {0} in the sofa', [chestnuts(20)]),
      Chance.dentist => tr('The dentist was not amused: pay {0}', [chestnuts(80)]),
      Chance.speeding => tr('Too fast on your scooter: pay {0}', [chestnuts(50)]),
      Chance.birthday => tr('It is your birthday! Everyone gives you {0}', [chestnuts(20)]),
      Chance.treats => tr('Ice cream for all: {0} to everyone', [chestnuts(20)]),
      Chance.toStart => tr('A tailwind carries you to Start'),
      Chance.toStation => tr('You catch the next train: on to the next station'),
      Chance.back => tr('Forgot your keys: go back three squares'),
      Chance.jail => tr('Caught with too many cookies: go to jail'),
      Chance.repairs => tr('The roofs leak: {0} for each house', [chestnuts(25)]),
    };

/// Rent day, for who sits at [seat]: the board, and what there is to do in the
/// middle of it.
class RentView extends StatelessWidget {
  const RentView(this.round, {super.key, this.seat, required this.names, this.onPlay});
  final RentDay round;
  final int? seat;
  final List<String> names;

  /// Null when it isn't the user's turn.
  final void Function(String move)? onPlay;

  static const _side = 8;

  /// Where a square is, in columns and rows: from the top left, clockwise.
  static Offset _place(int square) {
    final (side, step) = (square ~/ (_side - 1), square % (_side - 1));
    return switch (side) {
      0 => Offset(step.toDouble(), 0),
      1 => Offset(_side - 1, step.toDouble()),
      2 => Offset(_side - 1.0 - step, _side - 1),
      _ => Offset(0, _side - 1.0 - step),
    };
  }

  /// On the way from one square to the next, with a hop.
  static Offset _onTheWay(double walked) {
    final from = walked.floor(), part = walked - from, n = RentDay.squares.length;
    return Offset.lerp(_place(from % n), _place((from + 1) % n), part)! - Offset(0, 0.35 * sin(part * pi));
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 520),
      child: AspectRatio(
        aspectRatio: 1,
        child: LayoutBuilder(builder: (context, box) {
          final cell = box.maxWidth / _side;
          return Stack(
            children: [
              for (var i = 0; i < RentDay.squares.length; i++)
                Positioned.fromRect(
                  rect: (_place(i) * cell) & Size.square(cell),
                  child: _Cell(round, i, cell, names: names, onTap: () => _open(context, i)),
                ),
              Positioned.fill(
                left: cell,
                top: cell,
                right: cell,
                bottom: cell,
                child: Padding(padding: const EdgeInsets.all(6), child: _Middle(round, seat: seat, names: names, onPlay: onPlay)),
              ),
              for (var i = 0; i < names.length; i++)
                if (!round.out.contains(i))
                  TweenAnimationBuilder(
                    key: ValueKey('token $i'),
                    tween: Tween<double>(end: round.walked[i].toDouble()),
                    duration: Duration(milliseconds: still ? 0 : 1200),
                    curve: Curves.easeInOut,
                    builder: (_, walked, child) {
                      final at = (_onTheWay(walked) + Offset(0.06 + i % 3 * 0.29, 0.3 + i ~/ 3 * 0.32)) * cell;
                      return Positioned(left: at.dx, top: at.dy, child: child!);
                    },
                    child: IgnorePointer(child: RentToken(i, cell * 0.38)),
                  ),
            ],
          );
        }),
      ),
    );
  }

  Future<void> _open(BuildContext context, int square) async {
    final move = await showDialog<String>(context: context, builder: (_) => _Deed(round, square, names: names, mine: onPlay != null && seat == round.on));
    if (move != null) onPlay?.call(move);
  }
}

/// A small somebody in the colour of the player.
class RentToken extends StatelessWidget {
  const RentToken(this.seat, this.size, {super.key});
  final int seat;
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _TokenPainter(seat));
}

class _TokenPainter extends CustomPainter {
  _TokenPainter(this.seat);
  final int seat;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2, middle = size.center(Offset.zero);
    // Round, or with as many corners.
    final corners = const [0, 3, 4, 5, 6, 8][seat % 6];
    final up = corners == 3 ? r * 0.15 : 0.0;
    final shape = corners == 0
        ? (Path()..addOval(Rect.fromCircle(center: middle, radius: r * 0.88)))
        : (Path()
          ..addPolygon([
            for (var i = 0; i < corners; i++) middle + Offset(0, up) + Offset.fromDirection(2 * pi * i / corners - pi / 2 + (corners.isEven ? pi / corners : 0), r * 0.95),
          ], true));
    canvas
      ..drawPath(shape, Paint()..color = rentColor(seat))
      ..drawPath(
          shape,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeJoin = StrokeJoin.round
            ..strokeWidth = r * 0.2
            ..color = Colors.white);
    final face = middle + Offset(0, up);
    final white = Paint()..color = Colors.white;
    for (final side in const [-1, 1]) {
      canvas.drawCircle(face + Offset(side * r * 0.26, -r * 0.1), r * 0.12, white);
    }
    canvas.drawArc(
        Rect.fromCenter(center: face + Offset(0, r * 0.12), width: r * 0.6, height: r * 0.45),
        0.4,
        2.34,
        false,
        white
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = r * 0.12);
  }

  @override
  bool shouldRepaint(_TokenPainter old) => old.seat != seat;
}

class _Cell extends StatelessWidget {
  const _Cell(this.round, this.square, this.size, {required this.names, required this.onTap});
  final RentDay round;
  final int square;
  final double size;
  final List<String> names;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final s = RentDay.squares[square], owner = round.owners[square], houses = round.houses[square], pledged = round.pledged.contains(square);
    final note = !s.forSale ? null : owner == null ? '${s.price}' : pledged ? '🔒' : '${round.rentOf(square)}';
    return Semantics(
      button: true,
      label: [
        squareName(square),
        if (owner != null) names[owner] else if (s.forSale) tr('For sale: {0}', [s.price]),
        if (houses > 0) tr('Houses: {0}', [houses]),
      ].join(', '),
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.all(1),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: owner == null ? scheme.surfaceContainerHigh : Color.alphaBlend(rentColor(owner).withValues(alpha: 0.28), scheme.surface),
            borderRadius: BorderRadius.circular(size * 0.14),
            border: owner == null ? null : Border.all(color: rentColor(owner), width: 2),
          ),
          child: Column(
            children: [
              if (s.group >= 0)
                Container(
                  height: size * 0.22,
                  color: _groups[s.group],
                  alignment: Alignment.center,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [for (var i = 0; i < houses; i++) Icon(Icons.home, size: size * 0.2, color: Colors.white)],
                  ),
                ),
              Expanded(
                child: Opacity(
                  opacity: pledged ? 0.45 : 1,
                  child: FittedBox(child: Padding(padding: const EdgeInsets.all(2), child: Text(s.emoji, textScaler: TextScaler.noScaling))),
                ),
              ),
              if (note != null)
                Text(
                  note,
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(fontSize: size * 0.21, height: 1.15, fontWeight: owner == null ? FontWeight.w500 : FontWeight.w800, color: scheme.onSurface),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What happened last, and what can be done now.
class _Middle extends StatelessWidget {
  const _Middle(this.round, {required this.seat, required this.names, this.onPlay});
  final RentDay round;
  final int? seat;
  final List<String> names;
  final void Function(String move)? onPlay;

  String _said(News n) {
    final amount = chestnuts(n.amount);
    final text = switch (n.did) {
      Did.salary => tr('Past Start: {0}', [amount]),
      Did.bought => tr('{0} bought for {1}', [squareName(n.square!), amount]),
      Did.noBids => tr('Nobody wants {0}', [squareName(n.square!)]),
      Did.wonAuction => tr('{0} won for {1}', [squareName(n.square!), amount]),
      Did.rent => tr('{0} rent for {1}, to {2}', [amount, squareName(n.square!), names[n.other!]]),
      Did.tax => tr('{0} of taxes', [amount]),
      Did.card => chanceText(Chance.values[n.amount]),
      Did.pot => tr('{0} found in the park!', [amount]),
      Did.toJail => tr('off to jail'),
      Did.stays => tr('no double, still in jail'),
      Did.free => tr('out of jail'),
      Did.built => tr('a house on {0}', [squareName(n.square!)]),
      Did.sold => tr('a house on {0} sold', [squareName(n.square!)]),
      Did.pledged => tr('{0} pledged for {1}', [squareName(n.square!), amount]),
      Did.redeemed => tr('{0} is back', [squareName(n.square!)]),
      Did.traded => tr('a deal with {0}', [names[n.other!]]),
      Did.refused => tr('no deal with {0}', [names[n.other!]]),
      Did.broke => tr('broke!'),
    };
    return '${names[n.seat]}: $text';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme, play = onPlay;
    final small = theme.textTheme.bodySmall!.copyWith(color: scheme.onSurfaceVariant);
    final here = round.at(round.on);
    // Less when there is more to do.
    final told = round.end != null || play != null && const [Stage.auction, Stage.offer, Stage.debt].contains(round.stage) ? 0 : play == null || seat == null ? 4 : 2;
    final news = round.news.skip(max(0, round.news.length - told));
    final buttons = FilledButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 14));
    Widget go(String text, String move) => FilledButton(style: buttons, onPressed: () => play!(move), child: Text(text));
    Widget rather(String text, VoidCallback? on) => OutlinedButton(style: buttons.copyWith(backgroundColor: const WidgetStatePropertyAll(Colors.transparent)), onPressed: on, child: Text(text));

    final List<Widget> todo;
    if (round.end case final end?) {
      todo = [
        Text('🏆', style: theme.textTheme.displaySmall),
        for (final (place, i) in _byWealth().indexed)
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              RentToken(i, 18),
              Flexible(child: Text(names[i], overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: place == 0 && end.winner == i ? FontWeight.w800 : null))),
              Text(round.out.contains(i) ? tr('broke!') : chestnuts(round.scores[i])),
            ],
          ),
      ];
    } else if (play == null || seat == null) {
      todo = [
        if (round.stage == Stage.offer) _OfferText(round.offer!, names),
        Text(
          round.stage == Stage.auction ? tr('Auction: {0}. Waiting for the others.', [squareName(here)]) : tr('Waiting for {0}', [names[round.turn]]),
          textAlign: TextAlign.center,
          style: small,
        ),
      ];
    } else {
      final square = RentDay.squares[here], left = round.cash[seat!];
      todo = switch (round.stage) {
        Stage.roll => [
            if (round.jailed[seat!] > 0) Text(tr('You are in jail. A double gets you out, or wait: the third time you are free.'), textAlign: TextAlign.center, style: small),
            if (round.doubles > 0) Text(tr('A double: once more!'), style: small),
            FilledButton.icon(onPressed: () => play(RentDay.roll), icon: const Icon(Icons.casino_outlined), label: Text(tr('Roll the dice'))),
            Wrap(alignment: WrapAlignment.center, spacing: 6, children: [
              if (round.jailed[seat!] > 0 && left >= RentDay.bailCost) rather(tr('Pay {0}', [chestnuts(RentDay.bailCost)]), () => play(RentDay.bail)),
              if (round.canOffer && [for (var i = 0; i < RentDay.squares.length; i++) i].any(round.canTrade)) rather(tr('Trade'), () => _trade(context)),
            ]),
            if ([for (var i = 0; i < RentDay.squares.length; i++) i].any(round.canBuild)) Text(tr('Tap a street of yours to build'), style: small),
          ],
        Stage.buy => [
            Text('${square.emoji} ${squareName(here)}', style: theme.textTheme.titleMedium, textAlign: TextAlign.center),
            if (left >= square.price) go(tr('Buy for {0}', [chestnuts(square.price)]), RentDay.buy) else Text(tr('It costs {0}. To have more, tap a street of yours.', [chestnuts(square.price)]), textAlign: TextAlign.center, style: small),
            rather(round.setup.on(RentDay.auction, or: true) ? tr('Auction it') : tr('Leave it'), () => play(RentDay.pass)),
          ],
        Stage.auction => [_Bid(key: ValueKey(round.auctions), name: '${square.emoji} ${squareName(here)}', price: square.price, most: left, onBid: (n) => play(round.bid(n)))],
        Stage.offer => [
            _OfferText(round.offer!, names),
            Wrap(spacing: 6, children: [go(tr('Deal!'), RentDay.yes), rather(tr('No, thanks'), () => play(RentDay.no))]),
          ],
        Stage.debt => [
            Text(tr('You owe {0} and have {1}. Tap your streets to sell houses or pledge them.', [chestnuts(round.owes!.amount), chestnuts(left)]), textAlign: TextAlign.center),
          ],
      };
    }
    return Center(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            if (round.end == null)
              Text(
                [
                  round.lastRound > 0 ? tr('Round {0} of {1}', [round.count, round.lastRound]) : tr('Round {0}', [round.count]),
                  if (round.setup.on(RentDay.pot)) tr('in the park: {0}', [chestnuts(round.waiting)]),
                ].join(' · '),
                style: small,
              ),
            if (round.dice case (final a, final b)? when round.end == null)
              Row(mainAxisSize: MainAxisSize.min, spacing: 8, children: [_Die(a, key: ValueKey('a ${round.walked} $a')), _Die(b, key: ValueKey('b ${round.walked} $b'))]),
            for (final n in news) Text(_said(n), textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
            ...todo,
          ],
        ),
      ),
    );
  }

  List<int> _byWealth() => [for (var i = 0; i < names.length; i++) i]..sort((a, b) => round.scores[b].compareTo(round.scores[a]));

  Future<void> _trade(BuildContext context) async {
    final move = await showDialog<String>(context: context, builder: (_) => _Trade(round, names));
    if (move != null) onPlay?.call(move);
  }
}

class _OfferText extends StatelessWidget {
  const _OfferText(this.offer, this.names);
  final Offer offer;
  final List<String> names;

  @override
  Widget build(BuildContext context) {
    String side(List<int> squares, int money) => [for (final s in squares) '${RentDay.squares[s].emoji} ${squareName(s)}', if (money > 0) chestnuts(money)].join(', ');
    final gives = side(offer.gives, offer.pays), wants = side(offer.wants, offer.asks);
    return Text(
      [
        tr('A trade. Each gives:'),
        '${names[offer.from]}: ${gives.isEmpty ? tr('nothing') : gives}',
        '${names[offer.to]}: ${wants.isEmpty ? tr('nothing') : wants}',
      ].join('\n'),
      textAlign: TextAlign.center,
    );
  }
}

class _Die extends StatelessWidget {
  const _Die(this.eyes, {super.key});
  final int eyes;

  @override
  Widget build(BuildContext context) => Semantics(
        label: '$eyes',
        child: TweenAnimationBuilder(
          tween: Tween(begin: MediaQuery.disableAnimationsOf(context) ? 1.0 : 0.0, end: 1.0),
          duration: const Duration(milliseconds: 500),
          curve: Curves.easeOutBack,
          builder: (_, done, child) => Transform.rotate(angle: (1 - done) * 3, child: child),
          child: CustomPaint(size: const Size.square(30), painter: _DiePainter(eyes)),
        ),
      );
}

class _DiePainter extends CustomPainter {
  _DiePainter(this.eyes);
  final int eyes;

  @override
  void paint(Canvas canvas, Size size) {
    final box = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(size.width * 0.22));
    canvas
      ..drawRRect(box, Paint()..color = Colors.white)
      ..drawRRect(
          box.deflate(0.5),
          Paint()
            ..style = PaintingStyle.stroke
            ..color = const Color(0xff8a8a8a));
    const at = [
      [4],
      [0, 8],
      [0, 4, 8],
      [0, 2, 6, 8],
      [0, 2, 4, 6, 8],
      [0, 2, 3, 5, 6, 8],
    ];
    for (final e in at[eyes - 1]) {
      canvas.drawCircle(Offset(0.25 + e % 3 * 0.25, 0.25 + e ~/ 3 * 0.25) * size.width, size.width * 0.085, Paint()..color = const Color(0xff26262b));
    }
  }

  @override
  bool shouldRepaint(_DiePainter old) => old.eyes != eyes;
}

class _Bid extends StatefulWidget {
  const _Bid({super.key, required this.name, required this.price, required this.most, required this.onBid});
  final String name;
  final int price, most;
  final void Function(int amount) onBid;

  @override
  State<_Bid> createState() => _BidState();
}

class _BidState extends State<_Bid> {
  static const _step = 5;
  late int _bid = min(widget.price ~/ 2, widget.most) ~/ _step * _step;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), most = min(widget.most, widget.price * 2) ~/ _step * _step;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(tr('Auction: {0}', [widget.name]), style: theme.textTheme.titleSmall, textAlign: TextAlign.center),
        Text(tr('One bid each, and nobody sees the others.'), style: theme.textTheme.bodySmall, textAlign: TextAlign.center),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(tooltip: tr('Less'), onPressed: _bid < _step ? null : () => setState(() => _bid -= _step), icon: const Icon(Icons.remove)),
            Text(chestnuts(_bid), style: theme.textTheme.titleMedium),
            IconButton(tooltip: tr('More'), onPressed: _bid + _step > widget.most ? null : () => setState(() => _bid += _step), icon: const Icon(Icons.add)),
          ],
        ),
        if (most > 0)
          SizedBox(
            height: 30,
            child: Slider(value: min(_bid, most).toDouble(), max: most.toDouble(), divisions: most ~/ _step, onChanged: (v) => setState(() => _bid = v.round())),
          ),
        Wrap(spacing: 6, children: [
          FilledButton(onPressed: _bid == 0 ? null : () => widget.onBid(_bid), child: Text(tr('Bid'))),
          TextButton(onPressed: () => widget.onBid(0), child: Text(tr('Not for me'))),
        ]),
      ],
    );
  }
}

/// All about a square, and what its owner can do with it now.
class _Deed extends StatelessWidget {
  const _Deed(this.round, this.square, {required this.names, required this.mine});
  final RentDay round;
  final int square;
  final List<String> names;

  /// The user is on.
  final bool mine;

  @override
  Widget build(BuildContext context) {
    final s = RentDay.squares[square], owner = round.owners[square], theme = Theme.of(context);
    final now = owner == null || round.pledged.contains(square) ? null : round.rentOf(square);
    Widget line(String what, int cost, {bool on = false}) => Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(child: Text(what, style: TextStyle(fontWeight: on ? FontWeight.w800 : null))),
            Text(chestnuts(cost), style: TextStyle(fontWeight: on ? FontWeight.w800 : null)),
          ],
        );
    final what = switch (s.kind) {
      SquareKind.start => round.setup.on(RentDay.landing)
          ? tr('Whoever comes past gets {0}, and who lands here gets {1}', [chestnuts(RentDay.salary), chestnuts(RentDay.salary * 2)])
          : tr('Whoever comes past gets {0}', [chestnuts(RentDay.salary)]),
      SquareKind.chance => tr('Take a card and see'),
      SquareKind.tax => tr('Pay {0}', [chestnuts(RentDay.taxCost)]),
      SquareKind.jail => tr('Just visiting, unless you were sent here'),
      SquareKind.park => round.setup.on(RentDay.pot) ? tr('Whoever lands here gets all fines and taxes: {0}', [chestnuts(round.waiting)]) : tr('Have a rest. Nothing happens here.'),
      SquareKind.police => tr('Go straight to jail'),
      _ => null,
    };
    return AlertDialog(
      title: Text('${s.emoji} ${squareName(square)}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          if (what != null) Text(what),
          if (s.group >= 0) Container(height: 10, decoration: BoxDecoration(color: _groups[s.group], borderRadius: BorderRadius.circular(5))),
          if (s.forSale) ...[
            if (owner == null)
              Text(tr('For sale: {0}', [chestnuts(s.price)]), style: theme.textTheme.titleSmall)
            else
              Row(spacing: 6, children: [
                RentToken(owner, 20),
                Flexible(child: Text(names[owner], style: theme.textTheme.titleSmall)),
                if (round.pledged.contains(square)) Text('🔒 ${tr('Pledged: no rent')}'),
              ]),
            const SizedBox(height: 4),
            if (s.group >= 0) ...[
              line(tr('Rent'), s.rents[0], on: now == s.rents[0]),
              line(tr('With the whole colour'), s.rents[0] * 2, on: now == s.rents[0] * 2),
              for (var i = 1; i <= RentDay.mostHouses; i++) line(i == 1 ? tr('With a house') : tr('With {0} houses', [i]), s.rents[i], on: now == s.rents[i]),
              const Divider(),
              line(tr('A house costs'), s.house),
            ] else
              for (final (i, r) in s.rents.indexed) line(i == 0 ? tr('With one station') : tr('With {0} stations', [i + 1]), r, on: now == r),
          ],
          if (mine) ...[
            for (final (can, text, move) in [
              (round.canBuild(square), tr('Build a house: {0}', [chestnuts(s.house)]), RentDay.build(square)),
              (round.canSell(square), tr('Sell a house: get {0}', [chestnuts(s.house ~/ 2)]), RentDay.sell(square)),
              (round.canPledge(square), tr('Pledge it: get {0}', [chestnuts(s.pledge)]), RentDay.pledge(square)),
              (round.canRedeem(square), tr('Have it back for {0}', [chestnuts(s.redeem)]), RentDay.redeem(square)),
            ])
              if (can) FilledButton.tonal(onPressed: () => Navigator.of(context).pop(move), child: Text(text)),
          ],
        ],
      ),
      scrollable: true,
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Close')))],
    );
  }
}

class _Trade extends StatefulWidget {
  const _Trade(this.round, this.names);
  final RentDay round;
  final List<String> names;

  @override
  State<_Trade> createState() => _TradeState();
}

class _TradeState extends State<_Trade> {
  RentDay get _round => widget.round;
  late final _others = [for (var i = 0; i < widget.names.length; i++) if (i != _round.on && !_round.out.contains(i)) i];
  late int _to = _others.first;
  final _gives = <int>{}, _wants = <int>{};
  int _pays = 0, _asks = 0;

  Widget _side(String title, int seat, Set<int> picked, int money, void Function(int) set) {
    final most = _round.cash[seat] ~/ 10 * 10;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleSmall),
        Wrap(
          spacing: 6,
          children: [
            for (final s in _round.ownedBy(seat))
              if (_round.canTrade(s))
                FilterChip(
                  avatar: RentDay.squares[s].group < 0 ? null : CircleAvatar(backgroundColor: _groups[RentDay.squares[s].group]),
                  label: Text('${RentDay.squares[s].emoji} ${squareName(s)}'),
                  selected: picked.contains(s),
                  onSelected: (on) => setState(() => on ? picked.add(s) : picked.remove(s)),
                ),
          ],
        ),
        Row(
          children: [
            SizedBox(width: 64, child: Text(chestnuts(money))),
            Expanded(child: Slider(value: money.toDouble(), max: max(most, 10).toDouble(), divisions: max(most ~/ 10, 1), onChanged: most == 0 ? null : (v) => setState(() => set(v.round())))),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(tr('Trade')),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            if (_others.length > 1)
              Wrap(spacing: 6, children: [
                for (final i in _others)
                  ChoiceChip(
                    avatar: RentToken(i, 18),
                    label: Text(widget.names[i]),
                    selected: i == _to,
                    onSelected: (_) => setState(() {
                      _to = i;
                      _wants.clear();
                      _asks = 0;
                    }),
                  ),
              ]),
            _side(tr('You give'), _round.on, _gives, _pays, (n) => _pays = n),
            _side(tr('You get from {0}', [widget.names[_to]]), _to, _wants, _asks, (n) => _asks = n),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Cancel'))),
          FilledButton(
            onPressed: _gives.isEmpty && _wants.isEmpty
                ? null
                : () => Navigator.of(context).pop(RentDay.offerTo(_to, gives: [..._gives], pays: _pays, wants: [..._wants], asks: _asks)),
            child: Text(tr('Offer it')),
          ),
        ],
      );
}
