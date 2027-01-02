import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../calls/calls.dart';
import '../calls/group.dart';
import '../calls/media.dart' show Shown;
import '../chat/client.dart';
import '../chat/store.dart';
import '../words/tr.dart';
import 'group_screen.dart' show nameOf;
import 'session_icon.dart';

const _heard = Color(0xFF4CC27A);

/// Everybody in a group's call: all alike, or one large with the others below.
/// Says what of it is shown, so that no more is sent than that takes.
class GroupFaces extends StatelessWidget {
  const GroupFaces(this.call, {super.key, required this.calls, required this.client, required this.speaker, required this.onLarge});
  final Call call;
  final Calls calls;
  final ChatClient client;

  /// One large, the others small.
  final bool speaker;

  /// Somebody was tapped, or with null the one who is large.
  final void Function(String? by) onLarge;

  static const _gap = 6.0;

  @override
  Widget build(BuildContext context) {
    final group = call.group!, all = [...group.people.values]..sort((a, b) => a.by.compareTo(b.by));
    final front = speaker ? group.front : null;
    final sees = {for (final f in all) f.by: front == null ? (all.length == 1 ? Shown.large : Shown.grid) : f == front ? Shown.large : Shown.corner};
    // Not while it is built.
    scheduleMicrotask(() => calls.sees(sees));
    final me = _Face(
      address: client.account,
      client: client,
      name: tr('You'),
      muted: call.muted,
      picture: call.camera && !call.shows ? calls.picture(mine: true) : null,
    );
    Widget face(Fellow f) => GestureDetector(
          onTap: () => onLarge(f == front ? null : f.by),
          child: _Face(
            address: f.who,
            client: client,
            name: nameOf(client, f.who),
            muted: f.muted,
            loud: f.loud,
            waits: !f.connected,
            picture: !f.connected || !f.camera
                ? null
                : f.screen && f == front
                    // Small print on a screen can be brought closer.
                    ? InteractiveViewer(maxScale: 6, child: calls.pictureOf(f, whole: true))
                    : calls.pictureOf(f, whole: f.screen),
          ),
        );
    if (front != null) {
      final others = [me, for (final f in all) if (f != front) face(f)];
      return LayoutBuilder(builder: (context, box) {
        // Below it, or beside it on a wide screen.
        final wide = box.maxWidth > box.maxHeight, side = math.min(box.biggest.shortestSide * 0.26, 150.0);
        // A phone held sideways has no height for all in one line.
        final lines = wide && box.maxHeight < 300 && others.length > 2 ? 2 : 1, each = (others.length / lines).ceil();
        final row = Flex(
          direction: wide ? Axis.horizontal : Axis.vertical,
          mainAxisSize: MainAxisSize.min,
          spacing: _gap,
          children: [
            for (var i = 0; i < others.length; i += each)
              SizedBox(
                width: wide ? math.max(side, 80) : null,
                height: wide ? null : side * 1.2,
                child: Flex(
                  direction: wide ? Axis.vertical : Axis.horizontal,
                  mainAxisAlignment: MainAxisAlignment.center,
                  spacing: _gap,
                  children: [for (final o in others.skip(i).take(each)) Flexible(child: ConstrainedBox(constraints: BoxConstraints(maxWidth: math.max(side, 80), maxHeight: side * 1.2), child: SizedBox.expand(child: o)))],
                ),
              ),
          ],
        );
        return Flex(direction: wide ? Axis.horizontal : Axis.vertical, spacing: _gap, children: [Expanded(child: face(front)), row]);
      });
    }
    final tiles = [for (final f in all) face(f), me];
    return LayoutBuilder(builder: (context, box) {
      final across = columns(tiles.length, box.maxWidth / math.max(1, box.maxHeight));
      return Column(
        spacing: _gap,
        children: [
          for (var i = 0; i < tiles.length; i += across)
            Expanded(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: _gap,
                children: [
                  for (final t in tiles.skip(i).take(across))
                    // The last row can have fewer: they are as wide as the rest.
                    SizedBox(width: (box.maxWidth - _gap * (across - 1)) / across, child: t),
                ],
              ),
            ),
        ],
      );
    });
  }

  /// How many of [n] go beside each other, in a room that is [ratio] times as
  /// wide as high, so that their shorter sides are as long as can be.
  static int columns(int n, double ratio) {
    var best = 1, most = 0.0;
    for (var c = 1; c <= n; c++) {
      final side = math.min(ratio / c, 1 / (n / c).ceil());
      if (side > most + 1e-9) (best, most) = (c, side);
    }
    return best;
  }
}

/// One of them: their picture, or who it is.
class _Face extends StatelessWidget {
  const _Face({required this.address, required this.client, required this.name, required this.muted, this.loud = false, this.waits = false, this.picture});
  final String address, name;
  final ChatClient client;
  final bool muted, loud, waits;
  final Widget? picture;

  @override
  Widget build(BuildContext context) => Semantics(
        label: [name, if (waits) tr('Connecting…'), if (muted) tr('muted')].join(', '),
        excludeSemantics: true,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: const Color(0xFF23262B), borderRadius: BorderRadius.circular(16)),
          foregroundDecoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: loud ? _heard : Colors.transparent, width: 3)),
          child: LayoutBuilder(
            builder: (context, box) => Stack(
              fit: StackFit.expand,
              children: [
                picture ??
                    Center(
                      child: Opacity(
                        opacity: waits ? 0.4 : 1,
                        child: PersonIcon(client.person(address) ?? Contact(address: address, name: name), client: client, size: (box.biggest.shortestSide * 0.45).clamp(24.0, 120.0)),
                      ),
                    ),
                Align(
                  alignment: AlignmentDirectional.bottomStart,
                  child: Container(
                    margin: const EdgeInsets.all(6),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(10)),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 4,
                      children: [
                        if (muted || box.maxWidth > 72) Icon(muted ? Icons.mic_off : Icons.mic, size: 14, color: loud ? _heard : Colors.white),
                        // No room for both on the smallest.
                        if (!muted || box.maxWidth > 72) Flexible(child: Text(waits && box.maxWidth > 160 ? '$name · ${tr('Connecting…')}' : name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 13))),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

/// A call goes on in this group, and this device isn't in it.
class GoingCall extends ConsumerWidget {
  const GoingCall({super.key, required this.client, required this.chat});
  final ChatClient client;
  final String chat;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final calls = ref.watch(callsProvider);
    if (calls == null || !client.groups.has(chat)) return const SizedBox();
    return ListenableBuilder(
      listenable: calls,
      builder: (context, _) {
        final group = calls.going(chat);
        if (group == null) return const SizedBox();
        final scheme = Theme.of(context).colorScheme;
        return Semantics(
          liveRegion: true,
          child: Card(
            color: scheme.primaryContainer,
            margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
              child: Row(
                spacing: 12,
                children: [
                  Icon(Icons.call, color: scheme.onPrimaryContainer),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(tr('Call in progress'), style: TextStyle(color: scheme.onPrimaryContainer, fontWeight: FontWeight.w600)),
                        Text({for (final f in group.people.values) nameOf(client, f.who)}.join(', '), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: scheme.onPrimaryContainer)),
                      ],
                    ),
                  ),
                  if (!calls.busy) FilledButton(onPressed: group.full ? null : () => unawaited(calls.start(chat)), child: Text(group.full ? tr('Full') : tr('Join'))),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
