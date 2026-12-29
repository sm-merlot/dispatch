import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../chat/state.dart';
import '../device_model.dart';
import '../push/push.dart';
import '../report/log.dart';
import '../words/tr.dart';
import 'sealed_file.dart' show shareFile;
import 'settings_screen.dart' show appVersionProvider;

/// Shares a report as a file, with whatever app the user picks: this one may
/// be what doesn't work. All that is in it can be read first.
class ReportScreen extends ConsumerStatefulWidget {
  const ReportScreen({super.key});

  @override
  ConsumerState<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends ConsumerState<ReportScreen> {
  final _words = TextEditingController();
  String? _facts;

  @override
  void initState() {
    super.initState();
    unawaited(_read());
  }

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  Future<void> _read() async {
    // Whatever is wrong, the report has to come.
    Future<String> soon(Future<String> f) => f.timeout(const Duration(seconds: 3), onTimeout: () => '?').catchError((_) => '?');
    final version = await soon(ref.read(appVersionProvider.future));
    // A computer's name may be its owner's.
    final device = (await soon(deviceModel())).replaceFirst(RegExp(r' \(.*\)$'), '');
    final log = await appLog.text();
    if (!mounted) return;
    final now = DateTime.now();
    final chats = ref.read(chatsProvider);
    setState(() => _facts = [
          'Dispatch $version, $device, ${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
          'Now: ${now.toIso8601String().substring(0, 19).replaceFirst('T', ' ')}, UTC${now.timeZoneOffset.isNegative ? '-' : '+'}${now.timeZoneOffset.abs().toString().split(':').take(2).join(':')}',
          'Notifications allowed: ${ref.read(pushProvider).allowed ?? 'unknown'}',
          for (final MapEntry(key: address, value: client) in chats.entries)
            '${appLog.account(address)}: ${client.state.name}, ${client.store.waiting().length} messages wait',
          '',
          log,
        ].join('\n'));
  }

  String get _report => [if (_words.text.trim().isNotEmpty) '${_words.text.trim()}\n', _facts].join('\n');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Report a problem'))),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                TextField(
                  controller: _words,
                  minLines: 3,
                  maxLines: 8,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(labelText: tr('What went wrong, and when?'), border: const OutlineInputBorder()),
                ),
                const SizedBox(height: 16),
                Text(tr('You choose who gets the report and with which app. It has what you write here, and the text below: the app\'s version, your device and what the app did to stay connected. No messages, names or passwords.')),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    Builder(
                      builder: (context) => FilledButton.icon(
                        onPressed: _facts == null ? null : () => unawaited(shareFile(context, 'dispatch-report.txt', utf8.encode(_report))),
                        icon: const Icon(Icons.ios_share),
                        label: Text(tr('Share report')),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: _facts == null
                          ? null
                          : () async {
                              await Clipboard.setData(ClipboardData(text: _report));
                              if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Copied'))));
                            },
                      icon: const Icon(Icons.copy),
                      label: Text(tr('Copy')),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (_facts case final facts?)
                  // The newest lines; a long text would take long to lay out.
                  SelectableText(_tail(facts), style: theme.textTheme.bodySmall?.copyWith(fontFamily: 'monospace')),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The facts, then the newest part of a long log. The file has all of it.
  static String _tail(String text) {
    const most = 12000;
    if (text.length <= most) return text;
    final head = text.indexOf('\n\n');
    return '${text.substring(0, head)}\n\n…\n${text.substring(text.indexOf('\n', text.length - most) + 1)}';
  }
}
