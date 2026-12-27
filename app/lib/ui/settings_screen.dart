import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_name.dart';
import '../calls/system.dart';
import '../chat/state.dart';
import '../photos/photos.dart';
import '../push/push.dart';
import '../push/reader.dart';
import '../state.dart';
import '../update/update.dart';
import '../chat/accounts.dart';
import '../gifs/gifs.dart';
import 'account_screen.dart';
import 'accounts_screen.dart';
import 'accounts.dart';
import 'app_lock.dart';
import 'board_view.dart';
import 'call_devices_screen.dart';
import 'changes_screen.dart';
import 'backup_screen.dart';
import 'blocked_screen.dart';
import 'encryption_screen.dart';
import 'gif_key_dialog.dart';
import 'look_screen.dart';
import 'looks.dart';
import 'setup_screen.dart';
import '../words/language.dart';
import '../usage/usage.dart';
import '../words/tr.dart';

final appVersionProvider = FutureProvider<String>((_) async {
  final info = await PackageInfo.fromPlatform();
  return '${info.version} (${info.buildNumber})';
});

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final board = ref.watch(boardProvider).board;
    final server = ref.watch(configProvider).value;
    final account = ref.watch(accountProvider).value;
    final alone = ref.watch(aloneProvider);
    final chats = alone || board != null && board.chatDomain.isNotEmpty;
    final push = ref.watch(pushProvider);
    final want = ref.read(pushProvider.notifier).want;
    void go(Widget screen) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
    return Scaffold(
      appBar: AppBar(title: Text(tr('Settings'))),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              children: [
                if (account != null)
                  const Accounts()
                else if (chats)
                  ListTile(
                    leading: const Icon(Icons.person_outline),
                    title: Text(tr('Chat account')),
                    subtitle: Text(tr('Not signed in')),
                    onTap: () => go(const AccountScreen()),
                  ),
                // Only the server's admins get an answer.
                if (account != null && chats && ref.watch(serverAccountsProvider).hasValue)
                  ListTile(
                    leading: const Icon(Icons.group_add_outlined),
                    title: Text(tr('Accounts')),
                    subtitle: Text(tr('Invite people, and manage who is on the server')),
                    onTap: () => go(const AccountsScreen()),
                  ),
                if (account != null && chats)
                  ListTile(
                    leading: const Icon(Icons.devices_outlined),
                    title: Text(tr('Your devices')),
                    subtitle: Text(tr('For encrypted chats with people')),
                    onTap: () => go(const EncryptionScreen.mine()),
                  ),
                if (ref.watch(chatProvider) case final client? when account != null && chats)
                  ListTile(
                    leading: const Icon(Icons.block),
                    title: Text(tr('Blocked people')),
                    onTap: () => go(BlockedScreen(client)),
                  ),
                if (ref.watch(chatProvider) case final client? when account != null && chats)
                  ListTile(
                    leading: const Icon(Icons.inventory_2_outlined),
                    title: Text(tr('Backup and storage')),
                    subtitle: Text(tr('Take your messages to a new phone')),
                    onTap: () => go(BackupScreen(client)),
                  ),
                ListTile(
                  leading: const Icon(Icons.dns_outlined),
                  title: Text(tr('Board server')),
                  subtitle: Text(server?.url.host ?? tr('None. Shows Claude agents and alerts')),
                  onTap: () => go(SetupScreen(current: server)),
                ),
                ListTile(
                  title: Text(tr('Theme')),
                  subtitle: Text(switch (ref.watch(lookProvider).value) { null => '', final look => themeName(look, look.style) }),
                  onTap: () => go(const LookScreen()),
                ),
                ListTile(
                  // Found by those who can't read the rest.
                  title: Text(language == Language.english ? 'Language' : '${tr('Language')} (Language)'),
                  subtitle: Text(ref.watch(languageProvider)?.name ?? tr('As on this device: {0}', [Language.ofDevice.name])),
                  onTap: () => unawaited(_chooseLanguage(context, ref)),
                ),
                if (account != null)
                  ListTile(
                    title: const Text('GIFs'),
                    subtitle: Text(switch ((ref.watch(ownGifKeyProvider).value ?? '', ref.watch(gifKeyProvider))) {
                      (_, '') => tr('Off. They need a key from GIPHY'),
                      ('', _) => tr('From GIPHY, through your chat server\'s key'),
                      _ => tr('From GIPHY, with your own key'),
                    }),
                    onTap: () => showDialog<void>(context: context, builder: (_) => const GifKeyDialog()),
                  ),
                if (account != null && defaultTargetPlatform == TargetPlatform.macOS)
                  ListTile(
                    title: Text(tr('Calls')),
                    subtitle: Text(tr('Sound, microphone and camera')),
                    onTap: () => go(const CallDevicesScreen()),
                  ),
                _Header(tr('Notifications on this device')),
                if (push.allowed == false)
                  Padding(
                    padding: EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: Notice(tr('Notifications are turned off for {0} in this device\'s settings.', [appName])),
                  ),
                if (!alone) SwitchListTile(
                  title: Text(tr('Agents')),
                  subtitle: Text(tr('Messages and permission prompts')),
                  value: push.sessions,
                  onChanged: (on) => want(sessions: on),
                ),
                SwitchListTile(
                  title: Text(tr('People')),
                  subtitle: Text(ref.watch(chatProvider)?.canNotify == false
                      ? tr('Your chat server can\'t send any. Whoever runs it can turn on "push notifications" (XEP-0357)')
                      : tr('Messages from people you chat with')),
                  value: push.people,
                  onChanged: (on) => want(people: on),
                ),
                if (ref.watch(ringsLockedProvider).value == false)
                  ListTile(
                    title: Text(tr('Calls on the locked phone')),
                    subtitle: Text(tr('Android doesn\'t let a call fill the screen. Tap to allow it.')),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => unawaited(ref.read(callSystemProvider).allow()),
                  ),
                if (defaultTargetPlatform == TargetPlatform.android)
                  SwitchListTile(
                    title: Text(tr('Show what people write')),
                    subtitle: Text(tr('Not just "New message". This device then fetches and decrypts messages ' 'while the app is closed. New, and still being tried out.')),
                    value: ref.watch(pushTextsProvider).value ?? false,
                    onChanged: push.people ? ref.read(pushTextsProvider.notifier).set : null,
                  ),
                if (!alone) SwitchListTile(
                  title: Text(tr('Alerts')),
                  subtitle: Text(tr('When a new one starts firing')),
                  value: push.alerts,
                  onChanged: (on) => want(alerts: on),
                ),
                if (ref.watch(offerPhotosProvider).value case final offer?) ...[
                  _Header(tr('Chats on this device')),
                  SwitchListTile(
                    title: Text(tr('Offer new photos')),
                    subtitle: Text(tr('Asks "Send photo?" when you come back to a chat after taking one. ' 'Needs access to all your photos.')),
                    value: offer,
                    onChanged: (on) async {
                      final messenger = ScaffoldMessenger.of(context);
                      if (await ref.read(offerPhotosProvider.notifier).set(on)) return;
                      messenger.showSnackBar(SnackBar(
                          content: Text(tr('To use this, let {0} see all photos, in this device\'s settings.', [appName]))));
                    },
                  ),
                ],
                if (ref.watch(appLockProvider).value?.on case final on? when on || ref.watch(canLockProvider).value == true) ...[
                  _Header(tr('Lock')),
                  SwitchListTile(
                    title: Text(tr('Lock the app')),
                    subtitle: Text(tr('Asks for this device\'s lock when the app was out of sight for a minute. ' 'Notifications stay as they are.')),
                    value: on,
                    onChanged: ref.read(appLockProvider.notifier).set,
                  ),
                ],
                if (ref.watch(chatProvider) case final client? when account != null && chats) ...[
                  _Header(tr('What people see')),
                  ListenableBuilder(
                    listenable: client,
                    builder: (_, _) => Column(
                      children: [
                        SwitchListTile(
                          title: Text(tr('Online and typing')),
                          subtitle: Text(tr('When it is off, you don\'t see when others are online either.')),
                          value: !client.store.hidesOnline,
                          onChanged: (on) => client.setHidesOnline(!on),
                        ),
                        SwitchListTile(
                          title: Text(tr('When you have read a message')),
                          subtitle: Text(tr('When it is off, you don\'t see it of others either, and your other ' 'devices don\'t learn what you read here. Agents still do.')),
                          value: !client.store.hidesRead,
                          onChanged: (on) => client.setHidesRead(!on),
                        ),
                        SwitchListTile(
                          title: Text(tr('Preview links you send')),
                          subtitle: Text(tr('This device looks at the page while you write, and sends its title and picture along, ' 'encrypted. Whoever reads it doesn\'t contact the site.')),
                          value: !client.store.noPreviews,
                          onChanged: client.setPreviews,
                        ),
                      ],
                    ),
                  ),
                ],
                _Header(tr('Help to make it better')),
                SwitchListTile(
                  title: Text(tr('Count what is used')),
                  subtitle: Text(tr('Once a day the app sends how often things like stickers, calls and games were used. Only the numbers: no names, no chats, nothing you write. And a short code that tells chat servers apart, without saying which one is yours.')),
                  value: ref.watch(usageProvider),
                  onChanged: ref.read(usageProvider.notifier).set,
                ),
                _Header(tr('Versions')),
                if (ref.watch(appVersionProvider).value ?? '' case final version)
                  _Version(tr('App'), version, latest: board?.appLatest, onTap: () => go(ChangesScreen(Part.app, version: version.split(' ').first))),
                if (ref.watch(selfUpdateProvider).value != null) const _SelfUpdate(),
                if (!alone) _Version(tr('Board server'), switch (board) {
                  null => tr('Not connected'),
                  final b when b.serverVersion.isEmpty => tr('Unknown'),
                  final b => b.serverVersion,
                }, latest: board?.serverLatest,
                    onTap: board == null ? null : () => go(ChangesScreen(Part.board, version: board.serverVersion.split(' ').first))),
                if (!alone && board != null && board.agentVersion.isNotEmpty)
                  _Version(tr('Agent server'), board.agentVersion, latest: board.agentLatest,
                      onTap: () => go(ChangesScreen(Part.agents, version: board.agentVersion.split(' ').first))),
                ListTile(
                  title: Text(tr('Licenses')),
                  onTap: () => showLicensePage(context: context, applicationName: appName),
                ),
                ListTile(
                  title: Text(tr('Source code')),
                  trailing: const Icon(Icons.open_in_new),
                  onTap: () => unawaited(launchUrl(Uri.https('github.com', '/sm-merlot/dispatch'), mode: LaunchMode.externalApplication)),
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> _chooseLanguage(BuildContext context, WidgetRef ref) async {
  final chosen = await showDialog<(Language?,)>(
    context: context,
    builder: (context) => SimpleDialog(
      title: Text(tr('Language')),
      children: [
        for (final l in [null, ...Language.values])
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 24),
            title: Text(l?.name ?? tr('As on this device: {0}', [Language.ofDevice.name])),
            trailing: l == ref.read(languageProvider) ? const Icon(Icons.check) : null,
            onTap: () => Navigator.of(context).pop((l,)),
          ),
      ],
    ),
  );
  if (chosen != null) await ref.read(languageProvider.notifier).choose(chosen.$1);
}

class _Header extends StatelessWidget {
  const _Header(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 4),
      child: Semantics(
        header: true,
        child: Text(text, style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary)),
      ),
    );
  }
}

/// Whether [latest] is newer than [version], in words. Null when either isn't
/// known.
String? newsOf(String version, String latest) =>
    _parts(version) == null || _parts(latest) == null ? null : isNewer(latest, version) ? tr('{0} is out', [latest]) : tr('up to date');

/// Whether version [a] is newer than [b]. Not when either can't be read.
bool isNewer(String a, String b) {
  final (x, y) = (_parts(a), _parts(b));
  if (x == null || y == null) return false;
  for (var i = 0; i < 3; i++) {
    if (x[i] != y[i]) return x[i] > y[i];
  }
  return false;
}

List<int>? _parts(String version) {
  final m = RegExp(r'^(\d+)\.(\d+)\.(\d+)').firstMatch(version);
  return m == null ? null : [for (var i = 1; i <= 3; i++) int.parse(m[i]!)];
}

class _SelfUpdate extends ConsumerStatefulWidget {
  const _SelfUpdate();

  @override
  ConsumerState<_SelfUpdate> createState() => _SelfUpdateState();
}

class _SelfUpdateState extends ConsumerState<_SelfUpdate> {
  bool _busy = false;

  Future<void> _now() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    final said = await ref.read(selfUpdateProvider.notifier).now();
    if (mounted) setState(() => _busy = false);
    if (said != null) messenger.showSnackBar(SnackBar(content: Text(said)));
  }

  @override
  Widget build(BuildContext context) {
    final on = ref.watch(selfUpdateProvider).value ?? false;
    return Column(
      children: [
        SwitchListTile(
          title: Text(tr('Update by itself')),
          subtitle: Text(tr('Over Wi-Fi, while you aren\'t using it. Android asks once whether {0} may install apps.', [appName])),
          value: on,
          onChanged: (on) async {
            final messenger = ScaffoldMessenger.of(context);
            if (await ref.read(selfUpdateProvider.notifier).set(on)) return;
            messenger.showSnackBar(SnackBar(content: Text(tr('To use this, let {0} install apps, in this device\'s settings.', [appName]))));
          },
        ),
        if (on)
          ListTile(
            title: Text(tr('Update now')),
            subtitle: _busy ? const LinearProgressIndicator() : null,
            enabled: !_busy,
            onTap: _now,
          ),
      ],
    );
  }
}

class _Version extends StatelessWidget {
  const _Version(this.what, this.version, {this.latest, this.onTap});

  /// Shows what changed.
  final VoidCallback? onTap;
  final String? latest;
  final String what;
  final String version;

  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: ListTile(
          title: Text(what),
          subtitle: Text([version, ?newsOf(version, latest ?? '')].join(' · ')),
          trailing: onTap == null ? null : Text(tr('What\'s new'), style: Theme.of(context).textTheme.labelLarge?.copyWith(color: Theme.of(context).colorScheme.primary)),
          onTap: onTap,
        ),
      );
}
