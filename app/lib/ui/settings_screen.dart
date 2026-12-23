import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../app_name.dart';
import '../chat/state.dart';
import '../push/push.dart';
import '../state.dart';
import 'account_screen.dart';
import 'board_view.dart';
import 'encryption_screen.dart';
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
                if (board != null && board.chatDomain.isNotEmpty)
                  ListTile(
                    leading: const Icon(Icons.person_outline),
                    title: const Text('Chat account'),
                    subtitle: Text(account?.address ?? 'Not signed in'),
                    onTap: () => go(const AccountScreen()),
                  ),
                if (account != null && board != null && board.chatDomain.isNotEmpty)
                  ListTile(
                    leading: const Icon(Icons.devices_outlined),
                    title: const Text('Your devices'),
                    subtitle: const Text('For encrypted chats with people'),
                    onTap: () => go(const EncryptionScreen.mine()),
                  ),
                ListTile(
                  leading: const Icon(Icons.dns_outlined),
                  title: const Text('Server'),
                  subtitle: server == null ? null : Text(server.url.host),
                  onTap: () => go(SetupScreen(current: server)),
                ),
                const _Header('Notifications on this device'),
                if (push.allowed == false)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: Notice('Notifications are turned off for $appName in this device\'s settings.'),
                  ),
                SwitchListTile(
                  title: const Text('Agents'),
                  subtitle: const Text('Messages and permission prompts'),
                  value: push.sessions,
                  onChanged: (on) => want(sessions: on),
                ),
                SwitchListTile(
                  title: const Text('People'),
                  subtitle: const Text('Messages from people you chat with'),
                  value: push.people,
                  onChanged: (on) => want(people: on),
                ),
                SwitchListTile(
                  title: const Text('Alerts'),
                  subtitle: const Text('When a new one starts firing'),
                  value: push.alerts,
                  onChanged: (on) => want(alerts: on),
                ),
                const _Header('Versions'),
                _Version('App', ref.watch(appVersionProvider).value ?? ''),
                _Version('Server', switch (board) {
                  null => 'Not connected',
                  final b when b.serverVersion.isEmpty => 'Unknown',
                  final b => b.serverVersion,
                }),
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

class _Version extends StatelessWidget {
  const _Version(this.what, this.version);
  final String what;
  final String version;

  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: ListTile(title: Text(what), trailing: Text(version, style: Theme.of(context).textTheme.bodyMedium)),
      );
}
