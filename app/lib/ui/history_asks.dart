import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../chat/client.dart';
import '../chat/history_sync.dart';
import '../chat/state.dart';
import '../words/tr.dart';

/// Asks the user when a new device of the account wants the messages that are
/// here, whatever is open.
class HistoryAsks extends ConsumerStatefulWidget {
  const HistoryAsks({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<HistoryAsks> createState() => _HistoryAsksState();
}

class _HistoryAsksState extends ConsumerState<HistoryAsks> {
  ChatClient? _client;
  bool _open = false;

  /// Tapped beside: asked again when the app is opened the next time.
  final _later = <(int, DateTime)>{};

  @override
  void initState() {
    super.initState();
    ref.listenManual(chatProvider, fireImmediately: true, (_, client) {
      _client?.removeListener(_look);
      _client = client?..addListener(_look);
      _look();
    });
  }

  @override
  void dispose() {
    _client?.removeListener(_look);
    super.dispose();
  }

  AskingDevice? _next() => _client?.history.asking.where((a) => !_later.contains((a.id, a.at))).firstOrNull;

  void _look() {
    if (_open || _next() == null) return;
    _open = true;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => unawaited(_ask()))
      ..scheduleFrame();
  }

  Future<void> _ask() async {
    while (mounted) {
      final client = _client, device = _next();
      if (client == null || device == null) break;
      final yes = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(tr('Send your messages to {0}?', [device.name.isEmpty ? tr('your new device') : device.name])),
          content: Text(tr('This device signed in to your account and wants your older messages. Only send them if the device is yours. If you don\'t know it, change your password.')),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('Don\'t send'))),
            FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(tr('Send'))),
          ],
        ),
      );
      if (yes == null) {
        _later.add((device.id, device.at));
      } else if (!client.closed) {
        unawaited(client.history.answer(device, yes: yes));
      }
    }
    _open = false;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
