import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../gifs/gifs.dart';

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
              const Text('They come from GIPHY, which wants a key. Your chat server may give you one. '
                  'If not, make your own on GIPHY\'s site and enter it here. Leave it empty to go without your own.'),
              TextField(
                controller: _key,
                autocorrect: false,
                enableSuggestions: false,
                onSubmitted: (_) => _save(),
                decoration: const InputDecoration(labelText: 'Your key', border: OutlineInputBorder()),
              ),
              TextButton(
                onPressed: () => unawaited(launchUrl(Uri.https('developers.giphy.com', '/dashboard/'), mode: LaunchMode.externalApplication)),
                child: const Text('Open GIPHY\'s site'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
          FilledButton(onPressed: _save, child: const Text('Save')),
        ],
      );
}
