import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app_name.dart';
import '../chat/state.dart';
import '../chat/store.dart' show Contact;
import '../files/kept.dart';
import '../push/muted.dart';
import '../push/push.dart';
import '../state.dart';
import '../xmpp/link.dart';
import 'own_picture.dart';
import 'setup_screen.dart';

/// Asks for the XMPP account, and tries it before saving. With an account it
/// shows which, and can sign out.
class AccountScreen extends ConsumerStatefulWidget {
  const AccountScreen({super.key, this.first = false});

  /// The app starts here: there is nothing to go back to.
  final bool first;

  @override
  ConsumerState<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends ConsumerState<AccountScreen> {
  final _address = TextEditingController();
  final _password = TextEditingController();
  bool _checking = false;
  String? _error;

  @override
  void dispose() {
    _address.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    final address = ChatAccount.parseAddress(_address.text);
    if (address == null) return setState(() => _error = 'Enter the address as name@example.org.');
    if (_password.text.isEmpty) return setState(() => _error = 'Enter the password.');
    setState(() {
      _checking = true;
      _error = null;
    });
    final account = ChatAccount(address: address, password: _password.text);
    String? error;
    try {
      error = await ref.read(accountCheckProvider)(account);
      if (error == null) await ref.read(accountProvider.notifier).save(account);
    } on Exception catch (e) {
      error = 'Couldn\'t sign in: $e';
    }
    if (!mounted) return;
    setState(() {
      _checking = false;
      _error = error;
    });
    if (error == null && !widget.first) Navigator.of(context).pop(true);
  }

  Future<void> _signOut() async {
    final client = ref.read(chatProvider);
    final alone = ref.read(aloneProvider);
    await ref.read(pushProvider.notifier).leave();
    await client?.leave();
    client?.store.wipe();
    await keptFiles.clear();
    if (client != null) await noteMuted(client.store);
    await ref.read(accountProvider.notifier).save(null);
    if (!mounted) return;
    // Without a board server there is nothing left but to sign in again.
    final navigator = Navigator.of(context);
    alone ? navigator.popUntil((route) => route.isFirst) : navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final account = ref.watch(accountProvider).value;
    return Scaffold(
      appBar: AppBar(title: Text(widget.first ? appName : 'Chat account')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(24),
            children: account != null && !_checking
                ? [
                    if (ref.watch(chatProvider) case final client?) ...[
                      ChangePicture(
                        Contact(address: client.account),
                        client: client,
                        words: 'Your picture. The people you chat with see it.',
                        onSet: client.setOwnPicture,
                      ),
                      const SizedBox(height: 24),
                    ],
                    Text('Signed in as ${account.address}. Signing out removes the messages from this device. '
                        'Encrypted ones can\'t be read again afterwards without a backup: Settings, Backup and storage.'),
                    const SizedBox(height: 24),
                    OutlinedButton(onPressed: _signOut, child: const Text('Sign out')),
                  ]
                : [
                    Text(widget.first
                        ? 'Sign in with your chat address and password.'
                        : 'Chats with agents and people come over XMPP. Sign in with your account there.'),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _address,
                      keyboardType: TextInputType.emailAddress,
                      autocorrect: false,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(labelText: 'Address', border: OutlineInputBorder()),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _password,
                      obscureText: true,
                      onSubmitted: (_) => _checking ? null : _signIn(),
                      decoration: const InputDecoration(labelText: 'Password', border: OutlineInputBorder()),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 16),
                      Semantics(
                        liveRegion: true,
                        child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                      ),
                    ],
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed: _checking ? null : _signIn,
                      child: Text(_checking ? 'Signing in…' : 'Sign in'),
                    ),
                    if (widget.first) ...[
                      const SizedBox(height: 16),
                      TextButton(
                        onPressed: _checking
                            ? null
                            : () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SetupScreen())),
                        child: const Text('Connect to a board server'),
                      ),
                    ],
                  ],
          ),
        ),
      ),
    );
  }
}
