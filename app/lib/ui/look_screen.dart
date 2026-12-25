import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'looks.dart';
import 'theme.dart';

/// Light or dark, and the themes, each with a few messages in it.
class LookScreen extends ConsumerWidget {
  const LookScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chosen = ref.watch(lookProvider).value;
    final set = ref.read(lookProvider.notifier).set;
    return Scaffold(
      appBar: AppBar(title: const Text('Look')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                SegmentedButton<ThemeMode>(
                  segments: const [
                    ButtonSegment(value: ThemeMode.system, label: Text('System')),
                    ButtonSegment(value: ThemeMode.light, label: Text('Light'), icon: Icon(Icons.light_mode_outlined)),
                    ButtonSegment(value: ThemeMode.dark, label: Text('Dark'), icon: Icon(Icons.dark_mode_outlined)),
                  ],
                  selected: {?chosen?.mode},
                  emptySelectionAllowed: true,
                  onSelectionChanged: (s) {
                    if (s.firstOrNull case final mode?) set(mode: mode);
                  },
                ),
                for (final look in Look.values)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: _Sample(look, chosen: look == chosen?.look, onTap: () => set(look: look)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Sample extends StatelessWidget {
  const _Sample(this.look, {required this.chosen, required this.onTap});
  final Look look;
  final bool chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final around = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: chosen,
      label: look.title,
      excludeSemantics: true,
      onTap: onTap,
      child: Theme(
        data: appTheme(look, Theme.of(context).brightness),
        child: Builder(builder: (context) {
          final theme = Theme.of(context);
          final chat = ChatLook.of(context);
          Widget said(String text, {bool mine = false, bool last = true}) => Align(
                alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  margin: const EdgeInsets.only(top: 4),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: chat.bubble(mine: mine, last: last),
                  child: Text(text, style: chat.text(chat.ink(mine: mine))),
                ),
              );
          return Material(
            color: theme.colorScheme.surface,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: chosen ? around.primary : around.outlineVariant, width: chosen ? 3 : 1),
            ),
            child: InkWell(
              onTap: onTap,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
                    child: Row(
                      children: [
                        Expanded(child: Text(look.title, style: theme.textTheme.titleMedium)),
                        SizedBox.square(dimension: 24, child: chosen ? Icon(Icons.check_circle, color: theme.colorScheme.primary) : null),
                      ],
                    ),
                  ),
                  ChatBackground(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          said('The build is ready', last: false),
                          said('Shall I send it?'),
                          said('Yes please 🎉', mine: true),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
      ),
    );
  }
}
