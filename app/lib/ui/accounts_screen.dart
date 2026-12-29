import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../chat/accounts.dart';
import '../chat/state.dart';
import '../chat/store.dart';
import '../files/kept.dart';
import '../xmpp/link.dart';
import '../words/tr.dart';
import 'info_button.dart';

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

  /// What a group's link is for: its name, when this account knows it.
  String _group(String address) => ref.read(chatProvider)?.groups[address]?.title ?? tr('a group');

  Future<void> _more(AccountLink link) async {
    final most = await showDialog<int>(context: context, builder: (_) => _MoreDialog(link));
    if (most != null) await _do((admin) => admin.allow(link.token, most));
  }

  void _invite() => unawaited(_do((admin) async {
        final url = await admin.invite();
        if (mounted) unawaited(_show(url, null));
      }));

  Future<void> _delete(String user) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Delete {0}?', [user])),
        content: Text(tr('This deletes the account, with its messages and files on the server. It can\'t be undone, and the name can\'t be used again. Messages they sent stay with the people who got them.')),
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
                    ListTile(
                      leading: const Icon(Icons.group_add_outlined),
                      title: Text(tr('Invite a group')),
                      subtitle: Text(tr('One link for everyone')),
                      onTap: _busy
                          ? null
                          : () async {
                              await inviteGroup(context);
                              if (mounted) ref.invalidate(serverAccountsProvider);
                            },
                    ),
                    if (value.reports.isNotEmpty) header(tr('Reports')),
                    for (final r in value.reports)
                      ListTile(
                        leading: Icon(Icons.flag_outlined, color: theme.colorScheme.error),
                        title: Text(tr('{0} about {1}', [r.by, r.about])),
                        subtitle: Text([if (r.at case final at?) words.formatMediumDate(at), if (r.text.isNotEmpty) r.text].join('\n')),
                        trailing: IconButton(
                          onPressed: _busy ? null : () => unawaited(_do((admin) => admin.settled(r.id))),
                          tooltip: tr('Mark as resolved'),
                          icon: const Icon(Icons.check),
                        ),
                      ),
                    if (value.links.isNotEmpty) header(tr('Active links')),
                    for (final l in value.links)
                      if (l.group case final group?)
                        ListTile(
                          leading: const Icon(Icons.groups_outlined),
                          title: Text(tr('Invite to {0}', [_group(group)])),
                          subtitle: Text([
                            tr('{0} of {1} joined', [l.joined, l.most]),
                            tr('Until {0}', [words.formatMediumDate(l.ends)]),
                          ].join(' · ')),
                          onTap: () => unawaited(showDialog<void>(context: context, builder: (_) => _LinkDialog(l.url, group: _group(group), most: l.most))),
                          trailing: PopupMenuButton<VoidCallback>(
                            enabled: !_busy,
                            tooltip: tr('Options for {0}', [_group(group)]),
                            onSelected: (act) => act(),
                            itemBuilder: (_) => [
                              PopupMenuItem(value: () => unawaited(_more(l)), child: Text(tr('Change limit'))),
                              PopupMenuItem(value: () => unawaited(_do((admin) => admin.withdraw(l.token))), child: Text(tr('Revoke link'))),
                            ],
                          ),
                        )
                      else
                        ListTile(
                          leading: Icon(l.user == null ? Icons.mail_outline : Icons.key_outlined),
                          title: Text(l.user == null ? tr('Invite') : tr('Password reset for {0}', [l.user])),
                          subtitle: Text(tr('Until {0}', [words.formatMediumDate(l.ends)])),
                          onTap: () => unawaited(_show(l.url, l.user)),
                          trailing: IconButton(
                            onPressed: _busy ? null : () => unawaited(_do((admin) => admin.withdraw(l.token))),
                            tooltip: tr('Revoke link'),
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
                          if (a.files > 0) tr('{0} used', [sizeWords(a.files)]),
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
                                    child: Text(tr('Password reset link')),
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
                      Text(tr('Couldn\'t load the accounts.')),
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

/// Makes a link with which many people join a group: [group], or a new one.
Future<void> inviteGroup(BuildContext context, {Group? group}) async {
  final made = await showDialog<_GroupLink>(context: context, builder: (_) => _InviteGroupDialog(group));
  if (made == null || !context.mounted) return;
  await showDialog<void>(context: context, builder: (_) => _LinkDialog(made.url, group: made.group, most: made.most));
}

typedef _GroupLink = ({String url, String group, int most});

const _mostPeople = 100;

/// How many people, or null when that is no number from 1 to [_mostPeople].
int? _people(String text) => switch (int.tryParse(text.trim())) { final n? when n >= 1 && n <= _mostPeople => n, _ => null };

class _PeopleField extends StatelessWidget {
  const _PeopleField(this.field, {required this.onChanged, this.onDone, this.autofocus = false});
  final TextEditingController field;
  final VoidCallback onChanged;
  final VoidCallback? onDone;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => TextField(
        controller: field,
        autofocus: autofocus,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        onChanged: (_) => onChanged(),
        onSubmitted: (_) => onDone?.call(),
        decoration: InputDecoration(
          labelText: tr('Maximum number of people'),
          errorText: field.text.isEmpty || _people(field.text) != null ? null : tr('From 1 to {0}', [_mostPeople]),
          border: const OutlineInputBorder(),
        ),
      );
}

class _InviteGroupDialog extends ConsumerStatefulWidget {
  const _InviteGroupDialog(this.group);
  final Group? group;

  @override
  ConsumerState<_InviteGroupDialog> createState() => _InviteGroupDialogState();
}

class _InviteGroupDialogState extends ConsumerState<_InviteGroupDialog> {
  final _name = TextEditingController(), _most = TextEditingController();
  bool _busy = false;
  String? _error;

  /// The new group: when only the link failed, the next try is for the same.
  String? _made;

  @override
  void dispose() {
    _name.dispose();
    _most.dispose();
    super.dispose();
  }

  Future<void> _make() async {
    final admin = ref.read(accountsAdminProvider), client = ref.read(chatProvider), most = _people(_most.text);
    final name = widget.group?.title ?? _name.text.trim();
    if (_busy || admin == null || client == null || most == null || name.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final group = widget.group?.address ?? (_made ??= await client.groups.create(name, const []));
      final url = await admin.inviteGroup(group, most);
      if (mounted) Navigator.of(context).pop((url: url, group: name, most: most));
    } on LinkError catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = tr('That didn\'t work: {0}', [e]);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ready = !_busy && _people(_most.text) != null && (widget.group != null || _name.text.trim().isNotEmpty);
    return AlertDialog(
      title: Text(switch (widget.group) { null => tr('Invite a group'), final g => tr('Invite to {0}', [g.title]) }),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 16,
          children: [
            Row(
              children: [
                Expanded(child: Text(tr('Creates a link that anyone can join with.'))),
                InfoButton(tr('One link for everyone'), tr('Post it in your old group chat. People without an account create one when they open the link. People with an account join with that.')),
              ],
            ),
            if (widget.group == null)
              TextField(
                controller: _name,
                autofocus: true,
                enabled: _made == null,
                maxLength: 60,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.next,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(labelText: tr('Group name'), border: const OutlineInputBorder()),
              ),
            _PeopleField(_most, autofocus: widget.group != null, onChanged: () => setState(() {}), onDone: _make),
            if (_error case final error?)
              Semantics(liveRegion: true, child: Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error))),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Cancel'))),
        FilledButton(onPressed: ready ? _make : null, child: Text(_busy ? tr('One moment…') : tr('Create link'))),
      ],
    );
  }
}

class _MoreDialog extends StatefulWidget {
  const _MoreDialog(this.link);
  final AccountLink link;

  @override
  State<_MoreDialog> createState() => _MoreDialogState();
}

class _MoreDialogState extends State<_MoreDialog> {
  late final _most = TextEditingController(text: '${widget.link.most}');

  @override
  void dispose() {
    _most.dispose();
    super.dispose();
  }

  void _done() {
    if (_people(_most.text) case final most?) Navigator.of(context).pop(most);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(tr('Change limit')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 16,
          children: [
            Text(tr('{0} of {1} joined', [widget.link.joined, widget.link.most])),
            _PeopleField(_most, autofocus: true, onChanged: () => setState(() {}), onDone: _done),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Cancel'))),
          FilledButton(onPressed: _people(_most.text) == null ? null : _done, child: Text(tr('Save'))),
        ],
      );
}

class _LinkDialog extends StatelessWidget {
  const _LinkDialog(this.url, {this.user, this.group, this.most = 1});
  final String url;
  final String? user, group;
  final int most;

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(group != null ? tr('Invite to {0}', [group]) : user == null ? tr('Invite someone') : tr('Password reset for {0}', [user])),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 16,
            children: [
              Text(group != null
                  ? tr('Post this link in your old group chat. Up to {0} people can create an account with it. It works for 7 days, and you\'ll be told who joins.', [most])
                  : user == null
                  ? tr('Send this link to one person: it works once. They choose a name and password, and you become contacts.')
                  : tr('Only send this link to {0}: whoever opens it can set the password. It works once.', [user])),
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
  late final _address = TextEditingController(text: ref.read(accountProvider).value?.address);
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_address, _old, _new, _again]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_new.text.length < 10) return setState(() => _error = tr('The new password needs at least 10 characters.'));
    if (_new.text != _again.text) return setState(() => _error = tr('The new passwords don\'t match.'));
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
          'not-authorized' => tr('The old password is wrong.'),
          'not-acceptable' => tr('The server didn\'t accept this password.'),
          'service-unavailable' || 'feature-not-implemented' => tr('This server doesn\'t allow password changes here.'),
          final other => tr('That didn\'t work: {0}', [other]),
        };
      });
    }
    // The system may keep the new one.
    TextInput.finishAutofillContext();
    if (!mounted) return;
    final messages = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    messages.showSnackBar(SnackBar(content: Text(tr('Password changed. Your other devices will ask for the new one.'))));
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
            onDisposeAction: AutofillContextAction.cancel,
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(24),
              children: [
                // Tells a password manager whose password this is.
                TextField(
                  controller: _address,
                  readOnly: true,
                  autofillHints: const [AutofillHints.username],
                  decoration: InputDecoration(labelText: tr('Address'), border: const OutlineInputBorder()),
                ),
                const SizedBox(height: 16),
                field(_old, tr('Old password'), const [AutofillHints.password]),
                const SizedBox(height: 16),
                field(_new, tr('New password'), const [AutofillHints.newPassword]),
                const SizedBox(height: 16),
                field(_again, tr('Repeat new password'), const [AutofillHints.newPassword]),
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
