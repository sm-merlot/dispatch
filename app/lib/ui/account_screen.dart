import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app_name.dart';
import '../chat/state.dart';
import '../chat/store.dart' show Contact;
import '../files/kept.dart';
import '../omemo/files.dart' show isSealedFile;
import '../push/muted.dart';
import '../push/push.dart';
import '../state.dart';
import '../xmpp/link.dart';
import 'accounts_screen.dart';
import 'own_picture.dart';
import 'setup_screen.dart';
import '../words/tr.dart';

/// Asks for the XMPP account, and tries it before saving. With an account it
/// shows which, and can sign out.
class AccountScreen extends ConsumerStatefulWidget {
  const AccountScreen({super.key, this.first = false, this.another = false});

  /// For one more than those that are here.
  final bool another;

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
    if (address == null) return setState(() => _error = tr('Enter the address as name@example.org.'));
    if (_password.text.isEmpty) return setState(() => _error = tr('Enter the password.'));
    setState(() {
      _checking = true;
      _error = null;
    });
    final account = ChatAccount(address: address, password: _password.text);
    String? error;
    try {
      error = await ref.read(accountCheckProvider)(account);
      if (error == null) await ref.read(accountsProvider.notifier).add(account);
    } on Exception catch (e) {
      error = tr('Couldn\'t sign in: {0}', [e]);
    }
    if (!mounted) return;
    setState(() {
      _checking = false;
      _error = error;
    });
    if (error == null && !widget.first) Navigator.of(context).pop(true);
  }

  Future<void> _signOut() async {
    final account = ref.read(addressProvider);
    if (account == null) return;
    final client = ref.read(chatProvider);
    final accounts = ref.read(accountsProvider.notifier);
    final alone = ref.read(aloneProvider);
    final last = (ref.read(accountsProvider).value ?? const []).length < 2;
    await ref.read(pushProvider.notifier).leave();
    await client?.leave();
    if (last) {
      await keptFiles.clear();
    } else {
      // The other account keeps its own.
      await Future.wait([for (final url in client?.store.files() ?? const <String>[]) if (isSealedFile(url)) keptFiles.forget(url)]);
    }
    client?.store.wipe();
    await forgetMuted(account);
    await accounts.remove(account);
    // With another account the app starts anew.
    if (!mounted || !last) return;
    // Without a board server there is nothing left but to sign in again.
    final navigator = Navigator.of(context);
    alone ? navigator.popUntil((route) => route.isFirst) : navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final account = widget.another ? null : ref.watch(accountProvider).value;
    return Scaffold(
      appBar: AppBar(title: Text(widget.first ? appName : widget.another ? tr('Add an account') : tr('Chat account'))),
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
                        words: tr('Your picture. The people you chat with see it.'),
                        onSet: client.setOwnPicture,
                      ),
                      const SizedBox(height: 24),
                    ],
                    Text(tr('Signed in as {0}. Signing out removes the messages from this device. ' 'Encrypted ones can\'t be read again afterwards without a backup: Settings, Backup and storage.', [account.address])),
                    const SizedBox(height: 24),
                    OutlinedButton(
                      onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PasswordScreen())),
                      child: Text(tr('Change password')),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton(onPressed: _signOut, child: Text(tr('Sign out'))),
                  ]
                : [
                    Text(widget.first || widget.another
                        ? tr('Sign in with your chat address and password.')
                        : tr('Chats with agents and people come over XMPP. Sign in with your account there.')),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _address,
                      keyboardType: TextInputType.emailAddress,
                      autocorrect: false,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(labelText: tr('Address'), border: OutlineInputBorder()),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _password,
                      obscureText: true,
                      onSubmitted: (_) => _checking ? null : _signIn(),
                      decoration: InputDecoration(labelText: tr('Password'), border: OutlineInputBorder()),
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
                      child: Text(_checking ? tr('Signing in…') : tr('Sign in')),
                    ),
                    if (widget.first) ...[
                      const SizedBox(height: 16),
                      TextButton(
                        onPressed: _checking
                            ? null
                            : () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SetupScreen())),
                        child: Text(tr('Connect to a board server')),
                      ),
                    ],
                  ],
          ),
        ),
      ),
    );
  }
}
