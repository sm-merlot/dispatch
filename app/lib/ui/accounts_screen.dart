import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../chat/accounts.dart';
import '../chat/state.dart';
import '../files/kept.dart';
import '../xmpp/link.dart';
import '../words/tr.dart';

/// Who has an account on the chat server, for whoever manages it: invites
/// people, locks or deletes an account, and helps with a forgotten password.
class AccountsScreen extends ConsumerStatefulWidget {
  const AccountsScreen({super.key});

  @override
  ConsumerState<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends ConsumerState<AccountsScreen> {
  bool _busy = false;

  Future<void> _do(Future<void> Function(AccountsAdmin admin) act) async {
    final admin = ref.read(accountsAdminProvider);
    if (admin == null || _busy) return;
    setState(() => _busy = true);
    String? problem;
    try {
      await act(admin);
    } on LinkError catch (e) {
      problem = tr('That didn\'t work: {0}', [e]);
    }
    if (!mounted) return;
    setState(() => _busy = false);
    ref.invalidate(serverAccountsProvider);
    if (problem != null) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(problem)));
  }

  Future<void> _show(String url, String? user) => showDialog<void>(context: context, builder: (_) => _LinkDialog(url, user: user));

  void _invite() => unawaited(_do((admin) async {
        final url = await admin.invite();
        if (mounted) unawaited(_show(url, null));
      }));

  Future<void> _delete(String user) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Delete {0}?', [user])),
        content: Text(tr('The account goes, with its messages and files on the server. This can\'t be undone, ' 'and nobody can have this name again. What they sent to others stays there.')),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('Cancel'))),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(tr('Delete'), style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ),
        ],
      ),
    );
    if (sure == true) await _do((admin) => admin.delete(user));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final words = MaterialLocalizations.of(context);
    final found = ref.watch(serverAccountsProvider);
    Widget header(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 4),
          child: Semantics(header: true, child: Text(text, style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary))),
        );
    return Scaffold(
      appBar: AppBar(title: Text(tr('Accounts'))),
      floatingActionButton: found.hasValue
          ? FloatingActionButton.extended(onPressed: _busy ? null : _invite, icon: const Icon(Icons.person_add_alt), label: Text(tr('Invite')))
          : null,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: switch (found) {
              AsyncValue(:final value?) => ListView(
                  padding: const EdgeInsets.only(bottom: 88),
                  children: [
                    if (value.links.isNotEmpty) header(tr('Links that still work')),
                    for (final l in value.links)
                      ListTile(
                        leading: Icon(l.user == null ? Icons.mail_outline : Icons.key_outlined),
                        title: Text(l.user == null ? tr('Invite') : tr('New password for {0}', [l.user])),
                        subtitle: Text(tr('Until {0}', [words.formatMediumDate(l.ends)])),
                        onTap: () => unawaited(_show(l.url, l.user)),
                        trailing: IconButton(
                          onPressed: _busy ? null : () => unawaited(_do((admin) => admin.withdraw(l.token))),
                          tooltip: tr('Withdraw'),
                          icon: const Icon(Icons.close),
                        ),
                      ),
                    header(tr('Accounts')),
                    for (final a in value.all)
                      ListTile(
                        leading: Icon(a.locked ? Icons.lock_outline : Icons.person_outline),
                        title: Text(a.user),
                        subtitle: Text([
                          if (a.locked) tr('Locked'),
                          if (a.created case final at?) tr('Since {0}', [words.formatShortDate(at)]),
                          if (a.files > 0) tr('{0} of files', [sizeWords(a.files)]),
                        ].join(' · ')),
                        trailing: a.fixed
                            ? null
                            : PopupMenuButton<VoidCallback>(
                                enabled: !_busy,
                                tooltip: tr('Options for {0}', [a.user]),
                                onSelected: (act) => act(),
                                itemBuilder: (_) => [
                                  PopupMenuItem(
                                    value: () => unawaited(_do((admin) async {
                                      final url = await admin.reset(a.user);
                                      if (mounted) unawaited(_show(url, a.user));
                                    })),
                                    child: Text(tr('Link for a new password')),
                                  ),
                                  PopupMenuItem(
                                    value: () => unawaited(_do((admin) => admin.lock(a.user, !a.locked))),
                                    child: Text(a.locked ? tr('Unlock') : tr('Lock')),
                                  ),
                                  PopupMenuItem(value: () => unawaited(_delete(a.user)), child: Text(tr('Delete…'))),
                                ],
                              ),
                      ),
                  ],
                ),
              AsyncValue(hasError: true) => Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 12,
                    children: [
                      Text(tr('The accounts can\'t be fetched now.')),
                      OutlinedButton(onPressed: () => ref.invalidate(serverAccountsProvider), child: Text(tr('Try again'))),
                    ],
                  ),
                ),
              _ => const Center(child: CircularProgressIndicator()),
            },
          ),
        ),
      ),
    );
  }
}

class _LinkDialog extends StatelessWidget {
  const _LinkDialog(this.url, {this.user});
  final String url;
  final String? user;

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(user == null ? tr('Invite someone') : tr('New password for {0}', [user])),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 16,
            children: [
              Text(user == null
                  ? tr('Send this link to one person. They choose their own name and password, and you are in each other\'s contacts right away. It works once.')
                  : tr('Send this link to {0} only: whoever opens it can choose the password. It works once.', [user])),
              SelectableText(url),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              unawaited(Clipboard.setData(ClipboardData(text: url)));
              Navigator.of(context).pop();
            },
            child: Text(tr('Copy')),
          ),
          Builder(
            builder: (context) => FilledButton(
              onPressed: () {
                final box = context.findRenderObject()! as RenderBox;
                unawaited(SharePlus.instance.share(ShareParams(uri: Uri.parse(url), sharePositionOrigin: box.localToGlobal(Offset.zero) & box.size)));
              },
              child: Text(tr('Share')),
            ),
          ),
        ],
      );
}

/// Asks for the old and a new password of one's own account.
class PasswordScreen extends ConsumerStatefulWidget {
  const PasswordScreen({super.key});

  @override
  ConsumerState<PasswordScreen> createState() => _PasswordScreenState();
}

class _PasswordScreenState extends ConsumerState<PasswordScreen> {
  final _old = TextEditingController(), _new = TextEditingController(), _again = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_old, _new, _again]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_new.text.length < 10) return setState(() => _error = tr('The new password needs at least 10 characters.'));
    if (_new.text != _again.text) return setState(() => _error = tr('The two new passwords are not the same.'));
    final admin = ref.read(accountsAdminProvider);
    final account = ref.read(accountProvider).value;
    if (admin == null || account == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final now = _new.text;
    try {
      await admin.password(_old.text, now);
      await ref.read(accountsProvider.notifier).add(ChatAccount(address: account.address, password: now));
    } on LinkError catch (e) {
      if (!mounted) return;
      return setState(() {
        _busy = false;
        _error = switch (e.message) {
          'not-authorized' => tr('The old password is not right.'),
          'not-acceptable' => tr('The server doesn\'t take this password.'),
          'service-unavailable' || 'feature-not-implemented' => tr('This server doesn\'t let you change it here.'),
          final other => tr('That didn\'t work: {0}', [other]),
        };
      });
    }
    if (!mounted) return;
    final messages = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    messages.showSnackBar(SnackBar(content: Text(tr('Password changed. Your other devices ask for the new one.'))));
  }

  @override
  Widget build(BuildContext context) {
    Widget field(TextEditingController c, String label, Iterable<String> hints) => TextField(
          controller: c,
          obscureText: true,
          autofillHints: hints,
          textInputAction: c == _again ? TextInputAction.done : TextInputAction.next,
          onSubmitted: c == _again ? (_) => _busy ? null : _save() : null,
          decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
        );
    return Scaffold(
      appBar: AppBar(title: Text(tr('Change password'))),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: AutofillGroup(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(24),
              children: [
                field(_old, tr('Old password'), const [AutofillHints.password]),
                const SizedBox(height: 16),
                field(_new, tr('New password'), const [AutofillHints.newPassword]),
                const SizedBox(height: 16),
                field(_again, tr('New password again'), const [AutofillHints.newPassword]),
                if (_error case final error?) ...[
                  const SizedBox(height: 16),
                  Semantics(liveRegion: true, child: Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error))),
                ],
                const SizedBox(height: 24),
                FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? tr('Saving…') : tr('Change password'))),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
