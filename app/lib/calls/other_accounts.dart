import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../chat/client.dart';
import '../chat/peer.dart';
import '../chat/state.dart';
import 'calls.dart';

typedef _Hear = void Function(String chat, bool mine, Map<String, Object?> said);

/// Calls for the accounts that are not in front. Such an account comes in
/// front to take the call, and makes way again when it is over.
class OtherCalls extends Notifier<void> {
  final _hearing = <ChatClient, _Hear>{};
  Calls? _calls;

  /// Where the user was, while [_for] is in front for a call.
  ({String account, Peer? chat})? _before;
  String? _for;

  /// The call that was seen there. A late copy must not ring again.
  String? _call;
  final _past = <String>{};
  Timer? _patience;

  @override
  void build() {
    ref
      ..listen(chatsProvider, fireImmediately: true, (_, _) => _attach())
      ..listen(addressProvider, (_, front) {
        _attach();
        // The user went on to another account.
        if (front != _for) _forget();
      })
      ..listen(callsProvider, fireImmediately: true, (_, calls) {
        _calls?.removeListener(_look);
        _calls = calls?..addListener(_look);
        _look();
      })
      ..onDispose(() {
        _calls?.removeListener(_look);
        _patience?.cancel();
      });
  }

  void _attach() {
    final front = ref.read(addressProvider);
    final others = {for (final MapEntry(:key, :value) in ref.read(chatsProvider).entries) if (key != front) value};
    _hearing.removeWhere((client, hear) {
      if (others.contains(client)) return false;
      // In front its calls may listen there by now.
      if (client.onCall == hear) client.onCall = null;
      return true;
    });
    for (final client in others) {
      client.onCall = _hearing[client] ??= (chat, mine, said) => unawaited(_heard(client, chat, mine, said));
    }
  }

  Future<void> _heard(ChatClient client, String chat, bool mine, Map<String, Object?> said) async {
    final group = client.groups.has(chat);
    if (mine || (group ? said['what'] != 'here' || said['rings'] != 'true' : said['what'] != 'call') || Calls.isLate(said)) return;
    final id = said['id'];
    if (id is! String || _past.contains(id)) return;
    // From the one in front to this one: the user's other devices ring.
    if (_calls?.call?.id == id) {
      _past.add(id);
      return;
    }
    if (_calls?.busy ?? false) {
      _past.add(id);
      if (group) return;
      await client.sendCall(chat, {'id': id, 'what': 'end', 'by': 'busy', 'at': DateTime.now().toUtc().toIso8601String(), 'why': 'busy'});
      return;
    }
    await show(client.account);
    if (!ref.mounted) return;
    ref.read(callsProvider); // listens now
    if (client.onCall case final hear? when hear != _hearing[client]) hear(chat, mine, said);
  }

  /// Brings [address] in front for a call.
  Future<void> show(String address) async {
    final front = ref.read(addressProvider);
    if (front == null || front == address) return;
    _before ??= (account: front, chat: ref.read(openChatProvider));
    _for = address;
    _call = null;
    // The one who called may have given up meanwhile.
    _patience?.cancel();
    _patience = Timer(const Duration(seconds: 45), () {
      if (_call == null) unawaited(_goBack());
    });
    await ref.read(accountsProvider.notifier).show(address);
  }

  void _look() {
    if (_calls?.elsewhere case final account?) {
      _calls!.elsewhere = null;
      return unawaited(show(account));
    }
    if (_for == null || ref.read(addressProvider) != _for) return;
    if (_calls?.call case final call?) {
      _past.add(_call = call.id);
    } else if (_call != null) {
      unawaited(_goBack());
    }
  }

  void _forget() {
    _patience?.cancel();
    _before = _for = _call = null;
  }

  Future<void> _goBack() async {
    final before = _before;
    _forget();
    // Not when the user went on to something else there.
    if (before == null || ref.read(openChatProvider) != null) return;
    await ref.read(accountsProvider.notifier).show(before.account);
    if (before.chat case final chat? when ref.mounted) ref.read(openChatProvider.notifier).open(chat);
  }
}

final otherCallsProvider = NotifierProvider<OtherCalls, void>(OtherCalls.new);
