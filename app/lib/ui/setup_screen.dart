import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/board_client.dart';
import '../api/models.dart';
import '../chat/state.dart';
import '../state.dart';
import '../words/tr.dart';
import '../xmpp/link.dart' show ChatAccount;

/// Asks for the server's address and token, and checks them before saving.
class SetupScreen extends ConsumerStatefulWidget {
  const SetupScreen({super.key, this.current});
  final ServerConfig? current;

  @override
  ConsumerState<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends ConsumerState<SetupScreen> {
  late final _url = TextEditingController(text: widget.current?.url.toString());
  final _token = TextEditingController();
  bool _checking = false;
  String? _error;

  @override
  void dispose() {
    _url.dispose();
    _token.dispose();
    super.dispose();
  }

  /// Whose board it is: the account that the agents chat with, whichever is in
  /// front. The one that has it stays, when it can.
  Future<String?> _accountFor(ServerConfig config, Board board) async {
    final now = ref.read(boardAccountProvider).value;
    final all = [for (final a in ref.read(accountsProvider).value ?? const <ChatAccount>[]) a.address];
    if (all.length < 2) return now;
    final fits = ref.read(accountFitsProvider);
    for (final account in {?now, ...all}) {
      if (await fits(config, board, account)) return account;
    }
    return now;
  }

  Future<void> _connect() async {
    final url = ServerConfig.parseUrl(_url.text);
    final token = _token.text.trim();
    if (url == null) return setState(() => _error = tr('Enter the server\'s https address.'));
    if (token.isEmpty) return setState(() => _error = tr('Enter the token.'));
    setState(() {
      _checking = true;
      _error = null;
    });
    final config = ServerConfig(url: url, token: token);
    String? error;
    try {
      final board = await ref.read(boardConnectorProvider)(config).first;
      final account = await _accountFor(config, board);
      if (!mounted) return;
      final before = ref.read(boardAccountProvider).value;
      await ref.read(configOfProvider(account).notifier).save(config);
      // It takes the place of the one on this page.
      if (widget.current != null && before != account) await ref.read(configOfProvider(before).notifier).remove();
    } on WrongToken {
      error = tr('Wrong token.');
    } on ServerFailure catch (e) {
      error = e.message;
    } on Exception catch (e) {
      error = tr('Couldn\'t connect: {0}', [e]);
    }
    if (!mounted) return;
    setState(() {
      _checking = false;
      _error = error;
    });
    if (error == null) await Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('Board server'))),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(24),
              children: [
                Text(tr('For Claude agents and alerts. Get the address and token from whoever runs the server.')),
                const SizedBox(height: 16),
                TextField(
                  controller: _url,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(labelText: tr('Server address'), border: OutlineInputBorder()),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _token,
                  obscureText: true,
                  onSubmitted: (_) => _checking ? null : _connect(),
                  decoration: InputDecoration(labelText: tr('Token'), border: OutlineInputBorder()),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 16),
                  Semantics(
                    liveRegion: true,
                    child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  ),
                ],
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: _checking ? null : _connect,
                  child: Text(_checking ? tr('Connecting…') : tr('Connect')),
                ),
                if (widget.current != null) const AgentsAccount(),
              ],
            ),
          ),
        ),
      );
}

/// Whether the agents chat with an account on this device.
final _fitsProvider = FutureProvider.autoDispose.family<bool, String>((ref, account) async {
  final config = ref.watch(configProvider).value;
  ref.watch(boardProvider.select((v) => v.board?.chatDomain));
  final board = ref.read(boardProvider).board;
  return config == null || board == null || await ref.watch(accountFitsProvider)(config, board, account);
}, retry: (_, _) => null);

/// Which of the accounts on this device the agents chat with. Those that they
/// don't are there too, greyed out. Nothing with only one account.
class AgentsAccount extends ConsumerStatefulWidget {
  const AgentsAccount({super.key});

  @override
  ConsumerState<AgentsAccount> createState() => _AgentsAccountState();
}

class _AgentsAccountState extends ConsumerState<AgentsAccount> {
  /// Why the one that was chosen can't be.
  String? _error;

  Future<void> _choose(String account) async {
    String? error;
    try {
      if (!await ref.read(_fitsProvider(account).future)) {
        error = _wrong(account);
      } else if (mounted) {
        final config = ref.read(configProvider).value;
        if (config != null && account != ref.read(boardAccountProvider).value) {
          await ref.read(configOfProvider(account).notifier).save(config);
        }
      }
    } on ServerFailure catch (e) {
      error = tr('Couldn\'t connect: {0}', [e]);
      if (mounted) ref.invalidate(_fitsProvider(account));
    }
    if (mounted) setState(() => _error = error);
  }

  static String _wrong(String account) => tr('The board server isn\'t set up for {0}.', [account]);

  @override
  Widget build(BuildContext context) {
    final all = [for (final a in ref.watch(accountsProvider).value ?? const <ChatAccount>[]) a.address]..sort();
    final domain = ref.watch(boardProvider.select((v) => v.board?.chatDomain)) ?? '';
    final now = ref.watch(boardAccountProvider).value;
    if (all.length < 2 || domain.isEmpty || !all.contains(now)) return const SizedBox.shrink();
    // Until the server has answered, any may do.
    final fits = {for (final a in all) a: ref.watch(_fitsProvider(a)).value ?? true};
    final grey = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.5);
    Widget row(String account) => Row(
          spacing: 8,
          children: [
            Expanded(child: Text(account, overflow: TextOverflow.ellipsis, style: TextStyle(color: fits[account]! ? null : grey))),
            if (!fits[account]!) Icon(Icons.block, size: 18, color: Theme.of(context).colorScheme.error, semanticLabel: tr('Not for these agents')),
          ],
        );
    return Padding(
      padding: const EdgeInsets.only(top: 32),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: tr('Account for the agents'),
          border: const OutlineInputBorder(),
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          errorText: _error ?? (fits[now]! ? null : _wrong(now!)),
          errorMaxLines: 4,
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            isExpanded: true,
            value: now,
            items: [for (final a in all) DropdownMenuItem(value: a, child: row(a))],
            onChanged: (account) => unawaited(_choose(account!)),
          ),
        ),
      ),
    );
  }
}
