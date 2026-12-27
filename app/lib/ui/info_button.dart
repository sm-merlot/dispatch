import 'package:flutter/material.dart';

import '../words/tr.dart';

/// What not everybody needs to read: behind a button, so that the page stays
/// short.
class InfoButton extends StatelessWidget {
  const InfoButton(this.title, this.text, {super.key});
  final String title, text;

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: tr('More about {0}', [title]),
        visualDensity: VisualDensity.compact,
        iconSize: 20,
        icon: const Icon(Icons.info_outline),
        onPressed: () => showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(title),
            content: SingleChildScrollView(child: Text(text)),
            actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Close')))],
          ),
        ),
      );
}

/// A title with one.
class InfoTitle extends StatelessWidget {
  const InfoTitle(this.title, this.info, {super.key});
  final String title, info;

  @override
  Widget build(BuildContext context) => Row(children: [Flexible(child: Text(title)), InfoButton(title, info)]);
}
