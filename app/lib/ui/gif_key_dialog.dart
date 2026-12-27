import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../gifs/gifs.dart';
import '../words/tr.dart';

/// Asks for the user's own key for GIPHY.
class GifKeyDialog extends ConsumerStatefulWidget {
  const GifKeyDialog({super.key});

  @override
  ConsumerState<GifKeyDialog> createState() => _GifKeyDialogState();
}

class _GifKeyDialogState extends ConsumerState<GifKeyDialog> {
  late final _key = TextEditingController(text: ref.read(ownGifKeyProvider).value);

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  void _save() {
    unawaited(ref.read(ownGifKeyProvider.notifier).set(_key.text.trim()));
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('GIFs'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 16,
            children: [
              Text(tr('GIFs come from GIPHY and need a key. If your chat server doesn\'t provide one, get your own.')),
              TextField(
                controller: _key,
                autocorrect: false,
                enableSuggestions: false,
                onSubmitted: (_) => _save(),
                decoration: InputDecoration(labelText: tr('Your GIPHY key (optional)'), border: OutlineInputBorder()),
              ),
              TextButton(
                onPressed: () => unawaited(launchUrl(Uri.https('developers.giphy.com', '/dashboard/'), mode: LaunchMode.externalApplication)),
                child: Text(tr('Get a key')),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Cancel'))),
          FilledButton(onPressed: _save, child: Text(tr('Save'))),
        ],
      );
}
