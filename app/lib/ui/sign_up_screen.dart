import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../chat/sign_up.dart';
import '../chat/accounts.dart';
import '../chat/state.dart';
import '../push/push.dart' show tabProvider;
import '../xmpp/link.dart' show ChatAccount, LinkError, LinkState;
import '../words/tr.dart';

/// Opens the form when an invitation was tapped, over whatever is there.
class InvitationGate extends ConsumerStatefulWidget {
  const InvitationGate({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<InvitationGate> createState() => _InvitationGateState();
}

class _InvitationGateState extends ConsumerState<InvitationGate> {
  @override
  void initState() {
    super.initState();
    ref.listenManual(invitationProvider, fireImmediately: true, (_, link) {
      if (link == null) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (ref.read(invitationProvider.notifier).take() case final link?) unawaited(openInvitation(context, link));
      });
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

Future<void> openInvitation(BuildContext context, Uri link) =>
    Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => SignUpScreen(link)));

/// Makes an account with an invitation, and signs in with it. Also for a new
/// password, and to join a group with the account that is here.
class SignUpScreen extends ConsumerStatefulWidget {
  const SignUpScreen(this.link, {super.key});
  final Uri link;

  @override
  ConsumerState<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends ConsumerState<SignUpScreen> {
  final _name = TextEditingController(), _password = TextEditingController();
  late final _way = ref.read(signUpProvider)(widget.link);
  Invited? _invited;
  bool _busy = false, _shown = false;

  /// With an account they have, but not on this device.
  bool _have = false;
  Uri? _rules;

  /// The account is made, but signing in did not work yet.
  ChatAccount? _made;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_look());
    unawaited(_way.rules().then((page) {
      if (mounted) setState(() => _rules = page);
    }));
  }

  @override
  void dispose() {
    _name.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _look() => _try(() async {
        final invited = await _way.look();
        if (mounted) setState(() => _invited = invited);
      });

  Future<void> _try(Future<void> Function() act) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      await act();
    } on SignUpError catch (e) {
      error = e.message;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  Future<void> _go() async {
    final invited = _invited!, name = _name.text.trim(), password = _password.text;
    if (_made == null && !_have && password.length < invited.shortest) {
      return setState(() => _error = tr('The password needs at least {0} characters.', [invited.shortest]));
    }
    if (_made == null && invited.user == null && name.isEmpty) return setState(() => _error = tr('Choose a name.'));
    await _try(() async {
      if (_have) {
        final address = ChatAccount.parseAddress(name.contains('@') ? name : '$name@${invited.host}');
        if (address == null) throw SignUpError(tr('Enter the address as name@example.org.'));
        await _enter(ChatAccount(address: address, password: password));
        return _joinAs(address);
      }
      await _enter(_made ??= ChatAccount(address: await _way.make(name, password), password: password));
      _leave();
    });
  }

  Future<void> _enter(ChatAccount account) async {
    final String? problem;
    try {
      problem = await ref.read(accountCheckProvider)(account);
    } on Exception catch (e) {
      throw SignUpError(tr('Couldn\'t sign in: {0}', [e]));
    }
    if (problem != null) throw SignUpError(problem);
    // The system may keep the password.
    TextInput.finishAutofillContext();
    final tab = ref.read(tabProvider.notifier);
    await ref.read(accountsProvider.notifier).add(account);
    tab.showFor(account.address);
  }

  void _leave() {
    if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
  }

  /// Over the account's own connection: its server knows whether the link is one
  /// of its own.
  Future<void> _joinAs(String address) async {
    await ref.read(accountsProvider.notifier).show(address);
    AccountsAdmin? admin;
    for (var i = 0; i < 100 && mounted && admin == null; i++) {
      final client = ref.read(chatProvider);
      if (client != null && client.account == address && client.state == LinkState.online) admin = AccountsAdmin(client);
      if (admin == null) await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    if (!mounted) return;
    if (admin == null) throw SignUpError(tr('Can\'t reach the chat server. Try again in a moment.'));
    try {
      await admin.join(widget.link.pathSegments.last);
    } on LinkError catch (e) {
      throw SignUpError(switch (e.message) {
        'item-not-found' => tr('This link has expired or was already used. Ask for a new one.'),
        'not-allowed' => tr('This invitation is full. Ask whoever sent it to raise the limit.'),
        'forbidden' => tr('You were removed from this group. Ask whoever invited you.'),
        final other => tr('That didn\'t work: {0}', [other]),
      });
    }
    _leave();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final invited = _invited;
    final here = [
      if (invited != null && invited.group != null)
        for (final a in ref.watch(accountsProvider).value ?? const <ChatAccount>[])
          if (a.domain == invited.host) a,
    ];
    final fresh = invited?.user == null && !_have;
    return Scaffold(
      appBar: AppBar(title: Text(invited?.user == null ? tr('Your invitation') : tr('New password'))),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: AutofillGroup(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.all(24),
                children: [
                  if (invited == null)
                    if (_busy) const Center(child: CircularProgressIndicator()) else const SizedBox.shrink()
                  else ...[
                    if (invited.group case final group?) ...[
                      Text(tr('You\'re invited to {0}', [group]), style: theme.textTheme.headlineSmall),
                      const SizedBox(height: 16),
                    ],
                    for (final a in here) ...[
                      FilledButton(onPressed: _busy ? null : () => _try(() => _joinAs(a.address)), child: Text(tr('Join as {0}', [a.address]))),
                      const SizedBox(height: 16),
                    ],
                    Text(switch (invited) {
                      (user: final user?, host: final host, group: _, shortest: _) => tr('Choose a new password for {0}.', ['$user@$host']),
                      _ when _have => tr('Sign in with your account on {0}.', [invited.host]),
                      _ when here.isNotEmpty => tr('Or create another account:'),
                      _ => tr('Choose a name and password.'),
                    }),
                    const SizedBox(height: 16),
                    if (invited.user == null) ...[
                      TextField(
                        controller: _name,
                        enabled: _made == null,
                        autocorrect: false,
                        enableSuggestions: false,
                        autofillHints: [fresh ? AutofillHints.newUsername : AutofillHints.username],
                        textInputAction: TextInputAction.next,
                        decoration: InputDecoration(
                          labelText: tr('Name'),
                          suffixText: '@${invited.host}',
                          helperText: fresh ? tr('This is your address. It can\'t be changed later.') : null,
                          helperMaxLines: 2,
                          border: const OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    TextField(
                      controller: _password,
                      enabled: _made == null,
                      obscureText: !_shown,
                      autocorrect: false,
                      enableSuggestions: false,
                      autofillHints: [_have ? AutofillHints.password : AutofillHints.newPassword],
                      onSubmitted: (_) => _busy ? null : _go(),
                      decoration: InputDecoration(
                        labelText: tr('Password'),
                        helperText: _have ? null : tr('At least {0} characters', [invited.shortest]),
                        border: const OutlineInputBorder(),
                        // Seen, it need not be typed twice.
                        suffixIcon: IconButton(
                          onPressed: () => setState(() => _shown = !_shown),
                          tooltip: _shown ? tr('Hide the password') : tr('Show the password'),
                          icon: Icon(_shown ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                        ),
                      ),
                    ),
                  ],
                  if (_error case final error?) ...[
                    const SizedBox(height: 16),
                    Semantics(liveRegion: true, child: Text(error, style: TextStyle(color: theme.colorScheme.error))),
                  ],
                  const SizedBox(height: 24),
                  if (invited == null) ...[
                    if (!_busy) OutlinedButton(onPressed: _look, child: Text(tr('Try again'))),
                  ] else ...[
                    FilledButton(
                      onPressed: _busy ? null : _go,
                      child: Text(_busy
                          ? tr('One moment…')
                          : _made != null || _have
                              ? tr('Sign in')
                              : invited.user != null
                                  ? tr('Save and sign in')
                                  : tr('Create account')),
                    ),
                    if (invited.group != null && here.isEmpty && _made == null) ...[
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => setState(() {
                                  _have = !_have;
                                  _error = null;
                                }),
                        child: Text(_have ? tr('I don\'t have an account yet') : tr('I already have an account')),
                      ),
                    ],
                    if (fresh) ...[
                      const SizedBox(height: 16),
                      Text(tr('By creating an account you agree to the rules: no threats, no hate, nothing illegal.'), style: theme.textTheme.bodySmall, textAlign: TextAlign.center),
                      if (_rules case final page?)
                        TextButton(
                          onPressed: () => unawaited(launchUrl(page, mode: LaunchMode.externalApplication)),
                          child: Text(tr('Rules and privacy policy')),
                        ),
                    ],
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
