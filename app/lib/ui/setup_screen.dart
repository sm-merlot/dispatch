import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/board_client.dart';
import '../api/models.dart';
import '../chat/state.dart';
import '../state.dart';
import '../words/tr.dart';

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

  /// Whose board it is: the account on the chat server that the agents are on
  /// too (claude.example.org for example.org), whichever is in front.
  String? _accountFor(Board board) {
    final all = ref.read(accountsProvider).value ?? const [];
    bool near(String address) => '.${board.chatDomain}'.endsWith('.${address.split('@').last}');
    return all.where((a) => near(a.address)).firstOrNull?.address ?? ref.read(boardAccountProvider).value;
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
      await ref.read(configOfProvider(_accountFor(board)).notifier).save(config);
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
              ],
            ),
          ),
        ),
      );
}
