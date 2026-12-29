import 'package:flutter/material.dart';

import '../chat/client.dart';
import '../words/tr.dart';
import '../xmpp/link.dart' show LinkError;

/// What the user calls themselves, and a place to change it.
class OwnName extends StatefulWidget {
  const OwnName(this.client, {super.key});
  final ChatClient client;

  @override
  State<OwnName> createState() => _OwnNameState();
}

class _OwnNameState extends State<OwnName> {
  late final _name = TextEditingController(text: widget.client.ownName)..addListener(() => setState(() {}));
  late String _was = widget.client.ownName;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    widget.client.addListener(_heard);
  }

  @override
  void dispose() {
    widget.client.removeListener(_heard);
    _name.dispose();
    super.dispose();
  }

  /// From another device, or only now from the server.
  void _heard() {
    final now = widget.client.ownName;
    if (now == _was) return;
    if (_name.text == _was) _name.text = now;
    setState(() => _was = now);
  }

  Future<void> _save() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await widget.client.setOwnName(_name.text);
      if (!mounted) return;
      _name.text = widget.client.ownName;
      FocusScope.of(context).unfocus();
      messenger.showSnackBar(SnackBar(content: Text(tr('Saved'))));
    } on LinkError {
      messenger.showSnackBar(SnackBar(content: Text(tr('Can\'t reach the chat server. Try again in a moment.'))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final changed = tidyName(_name.text) != _was;
    return TextField(
      controller: _name,
      maxLength: 30,
      textCapitalization: TextCapitalization.words,
      onSubmitted: (_) => changed && !_busy ? _save() : null,
      decoration: InputDecoration(
        labelText: tr('Your name'),
        helperText: tr('People see it unless they gave you a name themselves. Anyone who knows your address can see it.'),
        helperMaxLines: 3,
        counterText: '',
        border: const OutlineInputBorder(),
        suffixIcon: changed ? IconButton(onPressed: _busy ? null : _save, icon: const Icon(Icons.check), tooltip: tr('Save')) : null,
      ),
    );
  }
}
