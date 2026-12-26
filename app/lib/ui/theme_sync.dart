import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../chat/state.dart';
import '../xmpp/link.dart';
import 'looks.dart';

/// Keeps the themes the same on all devices of the account, while one is
/// signed in.
final themeSyncProvider = Provider<void>((ref) {
  final client = ref.watch(chatProvider);
  if (client == null) return;
  final looks = ref.read(lookProvider.notifier);
  var gone = false, busy = false, again = false;

  Future<void> once() async {
    final theirs = await client.themes.fetch();
    if (gone) return;
    final mine = await looks.meet(client.account, theirs);
    if (gone || mine == null) return;
    await client.themes.put(mine.text);
    await looks.sent(mine.change);
  }

  Future<void> sync() async {
    again = true;
    if (busy) return;
    busy = true;
    try {
      while (again && !gone) {
        again = false;
        await once();
      }
    } on LinkError {
      // The next connection does it, or the next change.
    } finally {
      busy = false;
    }
  }

  client.themes.onNews = () => unawaited(sync());
  ref.listen(lookProvider, (_, _) {
    if (looks.unsent && client.state == LinkState.online) unawaited(sync());
  });
  ref.onDispose(() {
    gone = true;
    client.themes.onNews = null;
  });
  // Also without a connection.
  unawaited(looks.turnTo(client.account));
  if (client.state == LinkState.online) unawaited(sync());
});
