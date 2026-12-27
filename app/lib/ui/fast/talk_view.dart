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
  const TalkCard(this.talk, {super.key});
  final Talk talk;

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
                  FilledButton.icon(onPressed: () => talk.mute(!talk.muted), icon: Icon(talk.muted ? Icons.mic_off : Icons.mic), label: Text(talk.muted ? tr('Turn on the microphone') : tr('Mute'))),
                  TextButton(onPressed: talk.turnOff, child: Text(tr('Stop talking'))),
                ])
              : FilledButton.tonalIcon(onPressed: busy || talk.state == Talking.opening ? null : talk.turnOn, icon: const Icon(Icons.mic), label: Text(tr('Talk while you play'))),
          if (talk.refused) Text(tr('Dispatch may not use the microphone. You can allow it in the device\'s settings.'), textAlign: TextAlign.center, style: style),
          if (busy) Text(tr('Not during a call'), style: style),
        ]);
      },
    );
  }
}

/// During the game: the microphone, and who can be heard right now.
class TalkCorner extends StatelessWidget {
  const TalkCorner(this.scope, {super.key});
  final TalkScope scope;

  @override
  Widget build(BuildContext context) {
    final talk = scope.notifier!;
    return Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
      IconButton(
        tooltip: !talk.on ? tr('Talk while you play') : talk.muted ? tr('Turn on the microphone') : tr('Mute'),
        color: !talk.on ? Colors.white54 : talk.loud ? const Color(0xff7dffa0) : Colors.white,
        icon: Icon(talk.on && !talk.muted ? Icons.mic : Icons.mic_off),
        onPressed: switch (talk.state) { Talking.off => talk.turnOn, Talking.opening => null, Talking.on => () => talk.mute(!talk.muted) },
      ),
      IgnorePointer(
        child: Column(crossAxisAlignment: CrossAxisAlignment.end, spacing: 3, children: [
          for (final t in talk.talkers.values)
            if (t.loud)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(10)),
                child: Text(scope.nameOf(t.who), style: const TextStyle(color: Color(0xff7dffa0), fontSize: 13, fontWeight: FontWeight.w700)),
              ),
        ]),
      ),
    ]);
  }
}
