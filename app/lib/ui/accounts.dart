import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/models.dart';
import '../calls/calls.dart';
import '../chat/client.dart';
import '../chat/state.dart';
import '../chat/store.dart' show Contact;
import '../push/push.dart' show tabProvider;
import '../state.dart';
import '../xmpp/link.dart' show ChatAccount;
import 'account_screen.dart';
import 'session_icon.dart';
import 'unread.dart';
import '../words/tr.dart';

/// The agents that were on an account's board the last time it was in front.
final _agentsProvider = FutureProvider.family<Set<String>, String>((ref, account) async {
  ref.watch(addressProvider);
  final config = await ref.watch(configOfProvider(account).future);
  final last = config == null ? null : await KeptBoard.load(config);
  return {for (final s in last?.board.sessions ?? const <Session>[]) s.name};
});

/// [client] is null while its chats are being opened.
/// [apart]: its agents are on the board that is shown.
typedef OtherAccount = ({String address, ChatClient? client, Set<String> agents, bool apart});

/// The accounts that are not in front, the next one first.
List<OtherAccount> otherAccounts(WidgetRef ref) {
  final front = ref.watch(addressProvider);
  final chats = ref.watch(chatsProvider);
  final board = ref.watch(boardAccountProvider).value;
  final all = [for (final a in ref.watch(accountsProvider).value ?? const <ChatAccount>[]) a.address]..sort();
  final at = all.indexOf(front ?? '');
  return [for (final a in [...all.skip(at + 1), ...all.take(at < 0 ? 0 : at)]) (address: a, client: chats[a], apart: a == board, agents: ref.watch(_agentsProvider(a)).value ?? const {})];
}

/// How many messages are new, and people who ask to be added. Of the agents
/// only those with a card: the number must lead to something to open.
int newIn(OtherAccount account) {
  final client = account.client;
  if (client == null) return 0;
  final cards = {for (final name in account.agents) client.address(name)};
  // The agents of the board that is shown have their own tab.
  bool elsewhere(String chat) => account.apart && (client.isAgent(chat) || client.isBot(chat));
  var count = client.asking.where((a) => !elsewhere(a)).length;
  client.unread().forEach((chat, n) {
    if (elsewhere(chat)) return;
    if (!client.isAgent(chat) || client.isBot(chat) || cards.contains(chat)) count += n;
  });
  return count;
}

/// Shows the chats of [address]. Not during a call, which would end.
Future<void> switchAccount(BuildContext context, WidgetRef ref, String address) async {
  final messenger = ScaffoldMessenger.of(context);
  void say(String text) => messenger
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(text), behavior: SnackBarBehavior.floating, duration: const Duration(seconds: 2)));
  if (ref.read(callsProvider)?.busy ?? false) return say(tr('You can switch after the call.'));
  final tab = ref.read(tabProvider.notifier);
  await ref.read(accountsProvider.notifier).show(address);
  tab.showFor(address);
  say(address);
}

/// The accounts on this device, to go from one to the other, and to add one.
class Accounts extends ConsumerWidget {
  const Accounts({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final front = ref.watch(addressProvider);
    final chats = ref.watch(chatsProvider);
    final others = {for (final o in otherAccounts(ref)) o.address: o};
    // They keep their places when another one comes in front.
    final all = [for (final a in ref.watch(accountsProvider).value ?? const <ChatAccount>[]) a.address]..sort();
    void go(Widget screen) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
    Widget row(String address) {
      final client = chats[address], here = address == front;
      final count = switch (others[address]) { null => 0, final other => newIn(other) };
      return ListTile(
        leading: client == null
            ? const CircleAvatar(child: Icon(Icons.person_outline))
            : PersonIcon(Contact(address: address), client: client),
        title: Text(address.split('@').first),
        subtitle: Text(client?.cutOff ?? false ? '$address\n${tr('Not connected')}' : address),
        selected: here && all.length > 1,
        trailing: here
            ? all.length > 1 ? Icon(Icons.check, semanticLabel: tr('Current account')) : null
            : count > 0 ? Unread(count) : null,
        onTap: () => here ? go(const AccountScreen()) : unawaited(switchAccount(context, ref, address)),
      );
    }

    return ListenableBuilder(
      listenable: Listenable.merge(chats.values),
      builder: (context, _) => Column(
        children: [
          for (final address in all) row(address),
          ListTile(
            leading: const Icon(Icons.person_add_alt),
            title: Text(tr('Add an account')),
            onTap: () => go(const AccountScreen(another: true)),
          ),
        ],
      ),
    );
  }
}
