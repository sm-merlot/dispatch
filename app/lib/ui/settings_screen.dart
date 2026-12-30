import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_name.dart';
import '../calls/less_data.dart';
import '../calls/system.dart';
import '../chat/state.dart';
import '../computer.dart';
import '../push/push.dart';
import '../push/reader.dart';
import '../sound/sounds.dart';
import '../state.dart';
import '../update/update.dart';
import '../update/version.dart';
import '../chat/accounts.dart';
import '../gifs/gifs.dart';
import 'account_screen.dart';
import 'hidden_chats.dart';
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
import 'info_button.dart';
import 'look_screen.dart';
import 'looks.dart';
import 'report_screen.dart';
import 'setup_screen.dart';
import '../words/language.dart';
import '../usage/usage.dart';
import '../windows.dart';
import '../words/tr.dart';

final appVersionProvider = FutureProvider<String>((_) async {
  final info = await PackageInfo.fromPlatform();
  return '${info.version} (${info.buildNumber})';
});

/// What the settings are sorted into. Each has a page of its own, or stands
/// beside the list where there is room.
enum SettingsPart {
  look(Icons.palette_outlined),
  notifications(Icons.notifications_outlined),
  privacy(Icons.shield_outlined),
  chats(Icons.forum_outlined),
  server(Icons.dns_outlined),
  about(Icons.info_outline);

  const SettingsPart(this.icon);
  final IconData icon;

  String get title => switch (this) {
        look => tr('Appearance'),
        notifications => tr('Notifications'),
        privacy => tr('Privacy'),
        chats => tr('Chats and calls'),
        server => tr('Server'),
        about => tr('About'),
      };
}

/// Whether there are chats to have an account for: a board server may have none.
bool _hasChats(WidgetRef ref) => ref.watch(aloneProvider) || (ref.watch(boardProvider).board?.chatDomain.isNotEmpty ?? false);

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  /// What stands beside the list.
  var _open = SettingsPart.look;

  @override
  Widget build(BuildContext context) {
    ref.watch(languageProvider);
    final account = ref.watch(accountProvider).value;
    final alone = ref.watch(aloneProvider);
    final board = ref.watch(boardProvider).board;
    final push = ref.watch(pushProvider);
    // Only the server's admins get an answer.
    final admin = account != null && _hasChats(ref) && ref.watch(serverAccountsProvider).hasValue;
    final parts = [
      SettingsPart.look,
      SettingsPart.notifications,
      SettingsPart.privacy,
      if (account != null) SettingsPart.chats,
      if (!alone || admin) SettingsPart.server,
      SettingsPart.about,
    ];
    final version = ref.watch(appVersionProvider).value ?? '';
    String now(SettingsPart part) => switch (part) {
          SettingsPart.look => [
              if (ref.watch(lookProvider).value case final look?) themeName(look, look.style),
              ref.watch(languageProvider)?.name ?? Language.ofDevice.name,
            ].join(', '),
          SettingsPart.notifications when push.allowed == false => tr('Blocked by this device'),
          SettingsPart.notifications => switch ([if (push.people) tr('People'), if (!alone && push.sessions) tr('Agents'), if (!alone && push.alerts && ref.watch(hasAlertsProvider)) tr('Alerts')]) {
              [] => tr('Off'),
              final on => on.join(', '),
            },
          SettingsPart.privacy => '',
          SettingsPart.chats => account == null ? tr('Photos') : tr('Backup and storage'),
          SettingsPart.server => ref.watch(configProvider).value?.url.host ?? tr('Accounts'),
          SettingsPart.about => [version, ?newsOf(version, board?.appLatest ?? '')].join(' · '),
        };
    return Scaffold(
      // Not said here, that is the point of it: see hideChat.
      appBar: AppBar(title: GestureDetector(behavior: HitTestBehavior.opaque, onLongPress: () => showHiddenChats(context, ref), child: Text(tr('Settings')))),
      body: SafeArea(
        child: LayoutBuilder(builder: (context, space) {
          final beside = space.maxWidth >= 720;
          final open = parts.contains(_open) ? _open : SettingsPart.look;
          final list = ListView(
            children: [
              if (account != null)
                const Accounts()
              else if (_hasChats(ref))
                ListTile(
                  leading: const Icon(Icons.person_outline),
                  title: Text(tr('Chat account')),
                  subtitle: Text(tr('Not signed in')),
                  onTap: () => _go(context, const AccountScreen()),
                ),
              const Divider(),
              for (final part in parts)
                ListTile(
                  leading: Icon(part.icon),
                  title: Text(part.title),
                  subtitle: now(part).isEmpty ? null : Text(now(part),
                      style: part == SettingsPart.notifications && push.allowed == false ? TextStyle(color: Theme.of(context).colorScheme.error) : null),
                  selected: beside && part == open,
                  onTap: () => beside ? setState(() => _open = part) : _go(context, _PartScreen(part)),
                ),
              const SizedBox(height: 16),
            ],
          );
          if (!beside) return list;
          return Row(
            children: [
              SizedBox(width: 320, child: list),
              const VerticalDivider(width: 1),
              Expanded(child: _Part(open, key: ValueKey(open))),
            ],
          );
        }),
      ),
    );
  }
}

void _go(BuildContext context, Widget screen) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));

class _PartScreen extends ConsumerWidget {
  const _PartScreen(this.part);
  final SettingsPart part;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(languageProvider);
    return Scaffold(
      appBar: AppBar(title: Text(part.title)),
      body: SafeArea(child: _Part(part)),
    );
  }
}

class _Part extends ConsumerWidget {
  const _Part(this.part, {super.key});
  final SettingsPart part;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(languageProvider);
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: ListView(
          children: [
            ...switch (part) {
              SettingsPart.look => _look(context, ref),
              SettingsPart.notifications => _notifications(ref),
              SettingsPart.privacy => _privacy(context, ref),
              SettingsPart.chats => _chats(context, ref),
              SettingsPart.server => _server(context, ref),
              SettingsPart.about => _about(context, ref),
            },
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  List<Widget> _look(BuildContext context, WidgetRef ref) => [
        ListTile(
          title: Text(tr('Theme')),
          subtitle: Text(switch (ref.watch(lookProvider).value) { null => '', final look => themeName(look, look.style) }),
          onTap: () => _go(context, const LookScreen()),
        ),
        ListTile(
          // Found by those who can't read the rest.
          title: Text(language == Language.english ? 'Language' : '${tr('Language')} (Language)'),
          subtitle: Text(ref.watch(languageProvider)?.name ?? tr('Device language ({0})', [Language.ofDevice.name])),
          onTap: () => unawaited(_chooseLanguage(context, ref)),
        ),
      ];

  List<Widget> _notifications(WidgetRef ref) {
    final alone = ref.watch(aloneProvider);
    final push = ref.watch(pushProvider);
    final want = ref.read(pushProvider.notifier).want;
    return [
      if (push.allowed == false)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Notice(tr('Notifications for {0} are off in your device settings.', [appName])),
        ),
      SwitchListTile(
        title: Text(tr('People')),
        subtitle: ref.watch(chatProvider)?.canNotify == false ? Text(tr('Not supported by your chat server (XEP-0357)')) : null,
        value: push.people,
        onChanged: (on) => want(people: on),
      ),
      if (defaultTargetPlatform == TargetPlatform.android)
        SwitchListTile(
          title: Text(tr('Show message text')),
          subtitle: Text(tr('Beta')),
          value: ref.watch(pushTextsProvider).value ?? false,
          onChanged: push.people ? ref.read(pushTextsProvider.notifier).set : null,
        ),
      if (ref.watch(ringsLockedProvider).value == false)
        ListTile(
          title: Text(tr('Calls on the lock screen')),
          subtitle: Text(tr('Blocked by Android. Tap to allow.')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => unawaited(ref.read(callSystemProvider).allow()),
        ),
      if (!alone) ...[
        SwitchListTile(title: Text(tr('Agents')), value: push.sessions, onChanged: (on) => want(sessions: on)),
        if (ref.watch(hasAlertsProvider)) SwitchListTile(title: Text(tr('Alerts')), value: push.alerts, onChanged: (on) => want(alerts: on)),
      ],
      if (ref.watch(windowsDesktopProvider).value case final windows?) ...[
        SwitchListTile(
          title: Text(tr('Keep running when closed')),
          subtitle: Text(tr('Notifications only come while {0} runs', [appName])),
          value: windows.keeps,
          onChanged: ref.read(windowsDesktopProvider.notifier).setKeeps,
        ),
        SwitchListTile(title: Text(tr('Start with Windows')), value: windows.startup, onChanged: ref.read(windowsDesktopProvider.notifier).setStartup),
      ],
    ];
  }

  List<Widget> _privacy(BuildContext context, WidgetRef ref) {
    final client = ref.watch(accountProvider).value != null && _hasChats(ref) ? ref.watch(chatProvider) : null;
    return [
      if (ref.watch(appLockProvider).value?.on case final on? when on || ref.watch(canLockProvider).value == true)
        SwitchListTile(
          title: Text(tr('App lock')),
          subtitle: Text(tr('After a minute in the background')),
          value: on,
          onChanged: ref.read(appLockProvider.notifier).set,
        ),
      if (client != null) ...[
        ListTile(title: Text(tr('Your devices')), onTap: () => _go(context, const EncryptionScreen.mine())),
        ListTile(title: Text(tr('Blocked contacts')), onTap: () => _go(context, BlockedScreen(client))),
        ListenableBuilder(
          listenable: client,
          builder: (_, _) => Column(
            children: [
              SwitchListTile(
                title: Text(tr('Online and typing')),
                value: !client.store.hidesOnline,
                onChanged: (on) => client.setHidesOnline(!on),
              ),
              SwitchListTile(
                title: InfoTitle(tr('Read receipts'), tr('In groups too. When it is off, you don\'t see who has read your messages either. In a group your phone still tells how far you have read, so other apps could show it.')),
                value: !client.store.hidesRead,
                onChanged: (on) => client.setHidesRead(!on),
              ),
              SwitchListTile(
                title: InfoTitle(tr('Link previews'), tr('When you type a link in an encrypted chat, your device opens the page to make a preview, and sends it encrypted with your message. The website can see your IP address. The people you write to don\'t contact the website.')),
                subtitle: Text(tr('Made on your device')),
                value: !client.store.noPreviews,
                onChanged: client.setPreviews,
              ),
            ],
          ),
        ),
      ],
      SwitchListTile(
        title: InfoTitle(tr('Usage statistics'), tr('Once a day, Dispatch sends its developer:\n• how often each feature and game was used\n• the app version, language and system (Android, iOS or macOS)\n• a short code for your chat server, which fits thousands of server names\n\nNo names, addresses, chats or messages. When this is off, nothing is counted or sent.')),
        subtitle: Text(tr('No names, no messages')),
        value: ref.watch(usageProvider),
        onChanged: ref.read(usageProvider.notifier).set,
      ),
      if (ref.watch(privacyPageProvider).value case final page?)
        ListTile(
          title: Text(tr('Privacy policy')),
          trailing: const Icon(Icons.open_in_new),
          onTap: () => unawaited(launchUrl(page, mode: LaunchMode.externalApplication)),
        ),
    ];
  }

  List<Widget> _chats(BuildContext context, WidgetRef ref) {
    final account = ref.watch(accountProvider).value;
    return [
      if (ref.watch(chatProvider) case final client? when account != null && _hasChats(ref))
        ListTile(
          title: Text(tr('Backup and storage')),
          subtitle: Text(tr('Move to a new phone')),
          onTap: () => _go(context, BackupScreen(client)),
        ),
      if (account != null)
        ListTile(
          title: const Text('GIFs'),
          subtitle: Text(switch ((ref.watch(ownGifKeyProvider).value ?? '', ref.watch(gifKeyProvider))) {
            (_, '') => tr('Off. Needs a key from GIPHY'),
            ('', _) => tr('From GIPHY'),
            _ => tr('GIPHY, with your own key'),
          }),
          onTap: () => showDialog<void>(context: context, builder: (_) => const GifKeyDialog()),
        ),
      ValueListenableBuilder(
        valueListenable: sounds,
        builder: (_, on, _) => SwitchListTile(title: Text(tr('Game sounds')), value: on, onChanged: sounds.turn),
      ),
      if (account != null)
        ValueListenableBuilder(
          valueListenable: lessData,
          builder: (context, when, _) => ListTile(
            title: InfoTitle(tr('Use less data for calls'), tr('Video uses about a third of the data and is less sharp. The other person\'s app needs to be up to date.')),
            subtitle: Text(_whenLess(when)),
            onTap: () => _chooseLessData(context),
          ),
        ),
      if (account != null && onComputer)
        ListTile(
          title: Text(tr('Calls')),
          subtitle: Text(tr('Sound, microphone and camera')),
          onTap: () => _go(context, const CallDevicesScreen()),
        ),
    ];
  }

  List<Widget> _server(BuildContext context, WidgetRef ref) => [
        if (ref.watch(accountProvider).value != null && _hasChats(ref) && ref.watch(serverAccountsProvider).hasValue)
          ListTile(
            title: Text(tr('Accounts')),
            subtitle: Text(tr('Invite and manage people')),
            onTap: () => _go(context, const AccountsScreen()),
          ),
        const _BoardServer(),
      ];

  List<Widget> _about(BuildContext context, WidgetRef ref) {
    final board = ref.watch(boardProvider).board;
    final alone = ref.watch(aloneProvider);
    return [
      if (ref.watch(appVersionProvider).value ?? '' case final version)
        _Version(tr('App'), version, latest: board?.appLatest, onTap: () => _go(context, ChangesScreen(Part.app, version: version.split(' ').first))),
      if (ref.watch(selfUpdateProvider).value != null) const _SelfUpdate(),
      if (!alone)
        _Version(tr('Board server'), switch (board) {
          null => tr('Not connected'),
          final b when b.serverVersion.isEmpty => tr('Unknown'),
          final b => b.serverVersion,
        }, latest: board?.serverLatest,
            onTap: board == null ? null : () => _go(context, ChangesScreen(Part.board, version: board.serverVersion.split(' ').first))),
      if (!alone && board != null && board.agentVersion.isNotEmpty)
        _Version(tr('Agent server'), board.agentVersion, latest: board.agentLatest,
            onTap: () => _go(context, ChangesScreen(Part.agents, version: board.agentVersion.split(' ').first))),
      // Who has none finds it here, and not in the list.
      if (alone) const _BoardServer(),
      ListTile(
        title: Text(tr('Report a problem')),
        onTap: () => _go(context, const ReportScreen()),
      ),
      ListTile(
        title: Text(tr('Licences')),
        onTap: () => showLicensePage(context: context, applicationName: appName),
      ),
      ListTile(
        title: Text(tr('Source code')),
        trailing: const Icon(Icons.open_in_new),
        onTap: () => unawaited(launchUrl(Uri.https('github.com', '/sm-merlot/dispatch'), mode: LaunchMode.externalApplication)),
      ),
    ];
  }
}

class _BoardServer extends ConsumerWidget {
  const _BoardServer();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final server = ref.watch(configProvider).value;
    return ListTile(
      title: Text(tr('Board server')),
      subtitle: Text(server?.url.host ?? tr('For Claude agents and alerts')),
      onTap: () => _go(context, SetupScreen(current: server)),
    );
  }
}

String _whenLess(LessData when) => switch (when) {
      LessData.never => tr('Never'),
      LessData.mobile => tr('On mobile data'),
      LessData.always => tr('Always'),
    };

Future<void> _chooseLessData(BuildContext context) async {
  final chosen = await showDialog<LessData>(
    context: context,
    builder: (context) => SimpleDialog(
      title: Text(tr('Use less data for calls')),
      children: [
        for (final when in LessData.values)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 24),
            title: Text(_whenLess(when)),
            trailing: when == lessData.value ? const Icon(Icons.check) : null,
            onTap: () => Navigator.of(context).pop(when),
          ),
      ],
    ),
  );
  if (chosen != null) await lessData.choose(chosen);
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
            title: Text(l?.name ?? tr('Device language ({0})', [Language.ofDevice.name])),
            trailing: l == ref.read(languageProvider) ? const Icon(Icons.check) : null,
            onTap: () => Navigator.of(context).pop((l,)),
          ),
      ],
    ),
  );
  if (chosen != null) await ref.read(languageProvider.notifier).choose(chosen.$1);
}

/// Whether [latest] is newer than [version], in words. Null when either isn't
/// known.
String? newsOf(String version, String latest) =>
    versionParts(version) == null || versionParts(latest) == null ? null : isNewer(latest, version) ? tr('{0} available', [latest]) : tr('up to date');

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
          title: Text(tr('Automatic updates')),
          subtitle: Text(defaultTargetPlatform == TargetPlatform.windows ? tr('When you close it, or don\'t use it for a while') : tr('Over Wi-Fi, when not in use')),
          value: on,
          onChanged: (on) async {
            final messenger = ScaffoldMessenger.of(context);
            if (await ref.read(selfUpdateProvider.notifier).set(on)) return;
            messenger.showSnackBar(SnackBar(content: Text(tr('Allow {0} to install apps in your device settings.', [appName]))));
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
