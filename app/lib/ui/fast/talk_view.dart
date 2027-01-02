import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../calls/calls.dart';
import '../../games/talk.dart';
import '../../words/tr.dart';

/// Those who talk in this room, for what is shown inside of it.
class TalkScope extends InheritedNotifier<Talk> {
  const TalkScope({super.key, required Talk? talk, required this.nameOf, required super.child}) : super(notifier: talk);
  final String Function(String who) nameOf;

  /// Null where nobody can talk.
  static TalkScope? of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<TalkScope>();
    return scope?.notifier == null ? null : scope;
  }
}

/// While they wait: turns it on and off.
class TalkCard extends ConsumerWidget {
  const TalkCard(this.talk, {super.key, this.onCall});
  final Talk talk;

  /// Goes on in a call, where that is possible.
  final VoidCallback? onCall;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final calls = ref.watch(callsProvider);
    return ListenableBuilder(
      listenable: Listenable.merge([talk, calls]),
      builder: (context, _) {
        final busy = calls?.busy ?? false, style = Theme.of(context).textTheme.bodySmall;
        return Column(spacing: 4, children: [
          talk.on
              ? Wrap(alignment: WrapAlignment.center, spacing: 8, children: [
                  FilledButton.icon(onPressed: () => talk.mute(!talk.muted), icon: Icon(talk.muted ? Icons.mic_off : Icons.mic), label: Text(talk.muted ? tr('Unmute') : tr('Mute'))),
                  TextButton(onPressed: talk.turnOff, child: Text(tr('Leave voice chat'))),
                ])
              : FilledButton.tonalIcon(onPressed: busy || talk.state == Talking.opening ? null : talk.turnOn, icon: const Icon(Icons.mic), label: Text(tr('Voice chat'))),
          if (talk.on && talk.talkers.isNotEmpty && onCall != null) TextButton.icon(onPressed: onCall, icon: const Icon(Icons.call), label: Text(tr('Turn into a call'))),
          if (talk.refused) Text(tr('Allow Dispatch to use the microphone in your device settings.'), textAlign: TextAlign.center, style: style),
          if (busy) Text(tr('Not during a call'), style: style),
        ]);
      },
    );
  }
}

/// During the game: the microphone, also that of a call, and who can be heard right now.
class TalkCorner extends ConsumerWidget {
  const TalkCorner(this.scope, {super.key});
  final TalkScope scope;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final calls = ref.watch(callsProvider);
    return ListenableBuilder(listenable: Listenable.merge([calls]), builder: (_, _) => _corner(calls != null && calls.busy ? calls : null));
  }

  Widget _corner(Calls? calls) {
    final talk = scope.notifier!;
    if (calls != null) {
      final muted = calls.call!.muted;
      return IconButton(tooltip: muted ? tr('Unmute') : tr('Mute'), color: Colors.white, icon: Icon(muted ? Icons.mic_off : Icons.mic), onPressed: calls.toggleMute);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
      IconButton(
        tooltip: !talk.on ? tr('Voice chat') : talk.muted ? tr('Unmute') : tr('Mute'),
        color: !talk.on ? Colors.white54 : talk.loud ? const Color(0xff7dffa0) : Colors.white,
        icon: Icon(talk.on && !talk.muted ? Icons.mic : Icons.mic_off),
        onPressed: switch (talk.state) { Talking.off => talk.turnOn, Talking.opening => null, Talking.on => () => talk.mute(!talk.muted) },
      ),
      IgnorePointer(
        child: Column(crossAxisAlignment: CrossAxisAlignment.end, spacing: 3, children: [
          for (final t in talk.talkers.values)
            if (talk.on && t.connected) _Talker(scope.nameOf(t.who), muted: t.muted, loud: t.loud),
        ]),
      ),
    ]);
  }
}

/// Somebody in the voice chat, during a game: faint, and lit up while they speak.
class _Talker extends StatelessWidget {
  const _Talker(this.name, {required this.muted, required this.loud});
  final String name;
  final bool muted, loud;

  @override
  Widget build(BuildContext context) {
    final color = loud ? const Color(0xff7dffa0) : Colors.white;
    return Opacity(
      opacity: loud ? 1 : 0.6,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 130),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(10)),
        child: Row(mainAxisSize: MainAxisSize.min, spacing: 4, children: [
          Flexible(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w700))),
          Icon(muted ? Icons.mic_off : Icons.mic, size: 14, color: color, semanticLabel: muted ? tr('Muted') : null),
        ]),
      ),
    );
  }
}
