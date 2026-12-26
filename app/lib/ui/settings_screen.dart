import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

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
      appBar: AppBar(title: const Text('Settings')),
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
                    title: const Text('Chat account'),
                    subtitle: const Text('Not signed in'),
                    onTap: () => go(const AccountScreen()),
                  ),
                // Only the server's admins get an answer.
                if (account != null && chats && ref.watch(serverAccountsProvider).hasValue)
                  ListTile(
                    leading: const Icon(Icons.group_add_outlined),
                    title: const Text('Accounts'),
                    subtitle: const Text('Invite people, and manage who is on the server'),
                    onTap: () => go(const AccountsScreen()),
                  ),
                if (account != null && chats)
                  ListTile(
                    leading: const Icon(Icons.devices_outlined),
                    title: const Text('Your devices'),
                    subtitle: const Text('For encrypted chats with people'),
                    onTap: () => go(const EncryptionScreen.mine()),
                  ),
                if (ref.watch(chatProvider) case final client? when account != null && chats)
                  ListTile(
                    leading: const Icon(Icons.block),
                    title: const Text('Blocked people'),
                    onTap: () => go(BlockedScreen(client)),
                  ),
                if (ref.watch(chatProvider) case final client? when account != null && chats)
                  ListTile(
                    leading: const Icon(Icons.inventory_2_outlined),
                    title: const Text('Backup and storage'),
                    subtitle: const Text('Take your messages to a new phone'),
                    onTap: () => go(BackupScreen(client)),
                  ),
                ListTile(
                  leading: const Icon(Icons.dns_outlined),
                  title: const Text('Board server'),
                  subtitle: Text(server?.url.host ?? 'None. Shows Claude agents and alerts'),
                  onTap: () => go(SetupScreen(current: server)),
                ),
                ListTile(
                  title: const Text('Theme'),
                  subtitle: Text(switch (ref.watch(lookProvider).value) { null => '', final look => themeName(look, look.style) }),
                  onTap: () => go(const LookScreen()),
                ),
                if (account != null)
                  ListTile(
                    title: const Text('GIFs'),
                    subtitle: Text(switch ((ref.watch(ownGifKeyProvider).value ?? '', ref.watch(gifKeyProvider))) {
                      (_, '') => 'Off. They need a key from GIPHY',
                      ('', _) => 'From GIPHY, through your chat server\'s key',
                      _ => 'From GIPHY, with your own key',
                    }),
                    onTap: () => showDialog<void>(context: context, builder: (_) => const GifKeyDialog()),
                  ),
                if (account != null && defaultTargetPlatform == TargetPlatform.macOS)
                  ListTile(
                    title: const Text('Calls'),
                    subtitle: const Text('Sound, microphone and camera'),
                    onTap: () => go(const CallDevicesScreen()),
                  ),
                const _Header('Notifications on this device'),
                if (push.allowed == false)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: Notice('Notifications are turned off for $appName in this device\'s settings.'),
                  ),
                if (!alone) SwitchListTile(
                  title: const Text('Agents'),
                  subtitle: const Text('Messages and permission prompts'),
                  value: push.sessions,
                  onChanged: (on) => want(sessions: on),
                ),
                SwitchListTile(
                  title: const Text('People'),
                  subtitle: Text(ref.watch(chatProvider)?.canNotify == false
                      ? 'Your chat server can\'t send any. Whoever runs it can turn on "push notifications" (XEP-0357)'
                      : 'Messages from people you chat with'),
                  value: push.people,
                  onChanged: (on) => want(people: on),
                ),
                if (ref.watch(ringsLockedProvider).value == false)
                  ListTile(
                    title: const Text('Calls on the locked phone'),
                    subtitle: const Text('Android doesn\'t let a call fill the screen. Tap to allow it.'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => unawaited(ref.read(callSystemProvider).allow()),
                  ),
                if (defaultTargetPlatform == TargetPlatform.android)
                  SwitchListTile(
                    title: const Text('Show what people write'),
                    subtitle: const Text('Not just "New message". This device then fetches and decrypts messages '
                        'while the app is closed. New, and still being tried out.'),
                    value: ref.watch(pushTextsProvider).value ?? false,
                    onChanged: push.people ? ref.read(pushTextsProvider.notifier).set : null,
                  ),
                if (!alone) SwitchListTile(
                  title: const Text('Alerts'),
                  subtitle: const Text('When a new one starts firing'),
                  value: push.alerts,
                  onChanged: (on) => want(alerts: on),
                ),
                if (ref.watch(offerPhotosProvider).value case final offer?) ...[
                  const _Header('Chats on this device'),
                  SwitchListTile(
                    title: const Text('Offer new photos'),
                    subtitle: const Text('Asks "Send photo?" when you come back to a chat after taking one. '
                        'Needs access to all your photos.'),
                    value: offer,
                    onChanged: (on) async {
                      final messenger = ScaffoldMessenger.of(context);
                      if (await ref.read(offerPhotosProvider.notifier).set(on)) return;
                      messenger.showSnackBar(const SnackBar(
                          content: Text('To use this, let $appName see all photos, in this device\'s settings.')));
                    },
                  ),
                ],
                if (ref.watch(appLockProvider).value?.on case final on? when on || ref.watch(canLockProvider).value == true) ...[
                  const _Header('Lock'),
                  SwitchListTile(
                    title: const Text('Lock the app'),
                    subtitle: const Text('Asks for this device\'s lock when the app was out of sight for a minute. '
                        'Notifications stay as they are.'),
                    value: on,
                    onChanged: ref.read(appLockProvider.notifier).set,
                  ),
                ],
                if (ref.watch(chatProvider) case final client? when account != null && chats) ...[
                  const _Header('What people see'),
                  ListenableBuilder(
                    listenable: client,
                    builder: (_, _) => Column(
                      children: [
                        SwitchListTile(
                          title: const Text('Online and typing'),
                          subtitle: const Text('When it is off, you don\'t see when others are online either.'),
                          value: !client.store.hidesOnline,
                          onChanged: (on) => client.setHidesOnline(!on),
                        ),
                        SwitchListTile(
                          title: const Text('When you have read a message'),
                          subtitle: const Text('When it is off, you don\'t see it of others either, and your other '
                              'devices don\'t learn what you read here. Agents still do.'),
                          value: !client.store.hidesRead,
                          onChanged: (on) => client.setHidesRead(!on),
                        ),
                        SwitchListTile(
                          title: const Text('Preview links you send'),
                          subtitle: const Text('This device looks at the page while you write, and sends its title and picture along, '
                              'encrypted. Whoever reads it doesn\'t contact the site.'),
                          value: !client.store.noPreviews,
                          onChanged: client.setPreviews,
                        ),
                      ],
                    ),
                  ),
                ],
                const _Header('Versions'),
                if (ref.watch(appVersionProvider).value ?? '' case final version)
                  _Version('App', version, latest: board?.appLatest, onTap: () => go(ChangesScreen(Part.app, version: version.split(' ').first))),
                if (ref.watch(selfUpdateProvider).value != null) const _SelfUpdate(),
                if (!alone) _Version('Board server', switch (board) {
                  null => 'Not connected',
                  final b when b.serverVersion.isEmpty => 'Unknown',
                  final b => b.serverVersion,
                }, latest: board?.serverLatest,
                    onTap: board == null ? null : () => go(ChangesScreen(Part.board, version: board.serverVersion.split(' ').first))),
                if (!alone && board != null && board.agentVersion.isNotEmpty)
                  _Version('Agent server', board.agentVersion, latest: board.agentLatest,
                      onTap: () => go(ChangesScreen(Part.agents, version: board.agentVersion.split(' ').first))),
                ListTile(
                  title: const Text('Licenses'),
                  onTap: () => showLicensePage(context: context, applicationName: appName),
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
    _parts(version) == null || _parts(latest) == null ? null : isNewer(latest, version) ? '$latest is out' : 'up to date';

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
          title: const Text('Update by itself'),
          subtitle: const Text('Over Wi-Fi, while you aren\'t using it. Android asks once whether $appName may install apps.'),
          value: on,
          onChanged: (on) async {
            final messenger = ScaffoldMessenger.of(context);
            if (await ref.read(selfUpdateProvider.notifier).set(on)) return;
            messenger.showSnackBar(const SnackBar(content: Text('To use this, let $appName install apps, in this device\'s settings.')));
          },
        ),
        if (on)
          ListTile(
            title: const Text('Update now'),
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
          trailing: onTap == null ? null : Text('What\'s new', style: Theme.of(context).textTheme.labelLarge?.copyWith(color: Theme.of(context).colorScheme.primary)),
          onTap: onTap,
        ),
      );
}
