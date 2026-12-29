import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app_name.dart';
import '../chat/accounts.dart';
import '../chat/sign_up.dart';
import '../chat/state.dart';
import '../chat/store.dart' show Contact;
import '../files/kept.dart';
import '../omemo/files.dart' show isSealedFile;
import '../push/muted.dart';
import '../push/push.dart';
import '../state.dart';
import '../xmpp/link.dart';
import 'accounts_screen.dart';
import 'own_name.dart';
import 'own_picture.dart';
import 'sign_up_screen.dart';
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
    if (address == null) {
      final bare = _address.text.trim().isNotEmpty && !_address.text.contains('@');
      return setState(() => _error = bare ? tr('The server is missing. Add @ and its name, as in name@example.org.') : tr('Enter the address as name@example.org.'));
    }
    if (_password.text.isEmpty) return setState(() => _error = tr('Enter the password.'));
    setState(() {
      _checking = true;
      _error = null;
    });
    final account = ChatAccount(address: address, password: _password.text);
    String? error;
    try {
      error = await ref.read(accountCheckProvider)(account);
      final tab = ref.read(tabProvider.notifier);
      if (error == null) {
        // The system may keep the password.
        TextInput.finishAutofillContext();
        await ref.read(accountsProvider.notifier).add(account);
        tab.showFor(address);
      }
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

  /// For who can't tap the link: from a computer, or another app's browser.
  Future<void> _useInvitation() async {
    final link = await showDialog<Uri>(context: context, builder: (_) => const _LinkDialog());
    if (link != null && mounted) await openInvitation(context, link);
  }

  Future<void> _delete() async {
    final admin = ref.read(accountsAdminProvider);
    if (admin != null && await showDialog<bool>(context: context, builder: (_) => _DeleteDialog(admin)) == true) await _signOut();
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
          // Only a password that worked is worth keeping.
          child: AutofillGroup(
            onDisposeAction: AutofillContextAction.cancel,
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(24),
              children: account != null && !_checking
                  ? [
                      if (ref.watch(chatProvider) case final client?)
                        ListenableBuilder(
                          listenable: client,
                          builder: (context, _) => client.state == LinkState.refused ? _Again(account.address) : const SizedBox.shrink(),
                        ),
                      if (ref.watch(chatProvider) case final client?) ...[
                        ChangePicture(
                          Contact(address: client.account),
                          client: client,
                          words: tr('Visible to the people you chat with'),
                          onSet: client.setOwnPicture,
                        ),
                        const SizedBox(height: 16),
                        OwnName(client),
                        const SizedBox(height: 24),
                      ],
                      Text(tr('Signed in as {0}. Signing out removes your messages from this device. Back up first to keep the encrypted ones.', [account.address])),
                      const SizedBox(height: 24),
                      OutlinedButton(
                        onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PasswordScreen())),
                        child: Text(tr('Change password')),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton(onPressed: _signOut, child: Text(tr('Sign out'))),
                      const SizedBox(height: 12),
                      TextButton(
                        onPressed: _delete,
                        child: Text(tr('Delete account'), style: TextStyle(color: Theme.of(context).colorScheme.error)),
                      ),
                    ]
                  : [
                      if (widget.first || widget.another) ...[
                        Text(tr('Got an invitation? Tap its link, or paste it here.')),
                        const SizedBox(height: 12),
                        FilledButton.tonal(onPressed: _checking ? null : _useInvitation, child: Text(tr('Paste invitation link'))),
                        const SizedBox(height: 28),
                      ],
                      Text(widget.first || widget.another
                          ? tr('Or sign in with any XMPP account.')
                          : tr('Sign in with your XMPP account.')),
                      const SizedBox(height: 16),
                      TextField(
                        controller: _address,
                        keyboardType: TextInputType.emailAddress,
                        autocorrect: false,
                        autofillHints: const [AutofillHints.username],
                        textInputAction: TextInputAction.next,
                        decoration: InputDecoration(
                          labelText: tr('Address'),
                          // Also before one taps it: many write only their name.
                          floatingLabelBehavior: FloatingLabelBehavior.always,
                          hintText: 'name@example.org',
                          helperText: tr('Your whole address, with the @ and the server after it. Not sure? Ask whoever invited you.'),
                          helperMaxLines: 3,
                          border: const OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: _password,
                        obscureText: true,
                        autofillHints: const [AutofillHints.password],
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
                    ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Asks for the password again when the server no longer takes the one that is
/// kept here: it was changed on another device. The messages stay.
class _Again extends ConsumerStatefulWidget {
  const _Again(this.address);
  final String address;

  @override
  ConsumerState<_Again> createState() => _AgainState();
}

class _AgainState extends ConsumerState<_Again> {
  late final _address = TextEditingController(text: widget.address);
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _address.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    if (_password.text.isEmpty) return setState(() => _error = tr('Enter the password.'));
    setState(() {
      _busy = true;
      _error = null;
    });
    final account = ChatAccount(address: widget.address, password: _password.text);
    final accounts = ref.read(accountsProvider.notifier);
    String? error;
    try {
      error = await ref.read(accountCheckProvider)(account);
      if (error == null) {
        TextInput.finishAutofillContext();
        // Its chats start anew, and with them this goes.
        return await accounts.add(account);
      }
    } on Exception catch (e) {
      error = tr('Couldn\'t sign in: {0}', [e]);
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 16,
          children: [
            Text(tr('The server no longer accepts the password saved here. If you changed it on another device, enter the new one. Your messages stay.')),
            // Tells a password manager whose password this is.
            TextField(
              controller: _address,
              readOnly: true,
              autofillHints: const [AutofillHints.username],
              decoration: InputDecoration(labelText: tr('Address'), border: const OutlineInputBorder()),
            ),
            TextField(
              controller: _password,
              obscureText: true,
              autofillHints: const [AutofillHints.password],
              onSubmitted: (_) => _busy ? null : _signIn(),
              decoration: InputDecoration(labelText: tr('Password'), errorText: _error, errorMaxLines: 3, border: const OutlineInputBorder()),
            ),
            FilledButton(onPressed: _busy ? null : _signIn, child: Text(_busy ? tr('Signing in…') : tr('Sign in'))),
          ],
        ),
      );
}

class _LinkDialog extends StatefulWidget {
  const _LinkDialog();

  @override
  State<_LinkDialog> createState() => _LinkDialogState();
}

class _LinkDialogState extends State<_LinkDialog> {
  final _link = TextEditingController();

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final link = invitationIn(_link.text);
    void done() => Navigator.of(context).pop(link);
    return AlertDialog(
      title: Text(tr('Your invitation')),
      content: TextField(
        controller: _link,
        autofocus: true,
        keyboardType: TextInputType.url,
        autocorrect: false,
        onChanged: (_) => setState(() {}),
        onSubmitted: link == null ? null : (_) => done(),
        decoration: InputDecoration(
          labelText: tr('Invitation link'),
          errorText: _link.text.trim().isNotEmpty && link == null ? tr('This isn\'t a valid invitation link.') : null,
          errorMaxLines: 2,
          border: const OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Cancel'))),
        FilledButton(onPressed: link == null ? null : done, child: Text(tr('Next'))),
      ],
    );
  }
}

/// True once the server has deleted the account.
class _DeleteDialog extends StatefulWidget {
  const _DeleteDialog(this.admin);
  final AccountsAdmin admin;

  @override
  State<_DeleteDialog> createState() => _DeleteDialogState();
}

class _DeleteDialogState extends State<_DeleteDialog> {
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.admin.leave(_password.text);
      if (mounted) Navigator.of(context).pop(true);
    } on LinkError catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = switch (e.message) {
          'not-authorized' => tr('Wrong password.'),
          'not-allowed' => tr('This account can\'t be deleted here.'),
          'service-unavailable' || 'feature-not-implemented' => tr('You can\'t delete your account here. Ask whoever runs the server.'),
          final other => tr('That didn\'t work: {0}', [other]),
        };
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(tr('Delete your account?')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 16,
            children: [
              Text(tr('This permanently deletes your account, with its messages, contacts and files on the server and this device. Messages you sent stay with the people who got them.')),
              TextField(
                controller: _password,
                obscureText: true,
                autofillHints: const [AutofillHints.password],
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(labelText: tr('Password'), errorText: _error, errorMaxLines: 3, border: const OutlineInputBorder()),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(false), child: Text(tr('Cancel'))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error, foregroundColor: Theme.of(context).colorScheme.onError),
            onPressed: _busy || _password.text.isEmpty ? null : _delete,
            child: Text(tr('Delete account')),
          ),
        ],
      );
}
