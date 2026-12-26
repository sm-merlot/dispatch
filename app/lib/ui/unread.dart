import 'package:flutter/material.dart';
import '../words/tr.dart';

/// How many messages of a chat are unread.
class Unread extends StatelessWidget {
  const Unread(this.count, {super.key});
  final int count;

  @override
  Widget build(BuildContext context) => Semantics(
        label: count == 1 ? tr('1 unread message') : tr('{0} unread messages', [count]),
        excludeSemantics: true,
        child: Badge.count(
          count: count,
          backgroundColor: Theme.of(context).colorScheme.primary,
          textColor: Theme.of(context).colorScheme.onPrimary,
        ),
      );
}
