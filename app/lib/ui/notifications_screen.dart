import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app_name.dart';
import '../push/push.dart';
import 'board_view.dart';

/// What this device is told about.
class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final push = ref.watch(pushProvider);
    final want = ref.read(pushProvider.notifier).want;
    return Scaffold(
      appBar: AppBar(title: const Text('Notifications')),
      body: SafeArea(
        child: ListView(
          children: [
            if (push.allowed == false)
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Notice('Notifications are turned off for $appName in this device\'s settings.'),
              ),
            SwitchListTile(
              title: const Text('Sessions'),
              subtitle: const Text('Messages and permission prompts'),
              value: push.sessions,
              onChanged: (on) => want(sessions: on),
            ),
            SwitchListTile(
              title: const Text('Alerts'),
              subtitle: const Text('When a new one starts firing'),
              value: push.alerts,
              onChanged: (on) => want(alerts: on),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Text('Only for this device.'),
            ),
          ],
        ),
      ),
    );
  }
}
