import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'looks.dart';
import 'theme.dart';

/// The themes, and the parts of one that can be another's, with a few messages
/// to see it in. For all chats, with light or dark, or for one of them.
class LookScreen extends ConsumerWidget {
  const LookScreen({super.key, this.chat});
  final ({String key, String title})? chat;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chosen = ref.watch(lookProvider).value;
    final chat = this.chat;
    final own = chosen?.chats[chat?.key];
    final style = own ?? chosen?.style ?? const Style();
    final b = Theme.of(context).brightness;
    void set(Style? style) => ref.read(lookProvider.notifier).set(style, chat: chat?.key);
    return Scaffold(
      appBar: AppBar(title: Text(chat == null ? 'Look' : 'Look with ${chat.title}')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Column(
              children: [
                // It stays in sight.
                Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 8), child: _Preview(style)),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.only(bottom: 24),
                    children: [
                      if (chat == null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                          child: SegmentedButton<ThemeMode>(
                            segments: const [
                              ButtonSegment(value: ThemeMode.system, label: Text('System')),
                              ButtonSegment(value: ThemeMode.light, label: Text('Light'), icon: Icon(Icons.light_mode_outlined)),
                              ButtonSegment(value: ThemeMode.dark, label: Text('Dark'), icon: Icon(Icons.dark_mode_outlined)),
                            ],
                            selected: {?chosen?.mode},
                            emptySelectionAllowed: true,
                            onSelectionChanged: (s) {
                              if (s.firstOrNull case final mode?) ref.read(lookProvider.notifier).setMode(mode);
                            },
                          ),
                        )
                      else
                        SwitchListTile(
                          title: const Text('A look of its own'),
                          subtitle: const Text('When it is off, this chat looks like all others.'),
                          value: own != null,
                          onChanged: (on) => set(on ? style : null),
                        ),
                      _Row('Theme', [
                        for (final look in Look.values)
                          // The parts chosen from elsewhere go: a theme is to look like itself.
                          _Tile(look.title, chosen: style.look == look, onTap: () => set(Style(look: look)), child: _Mini(Style(look: look), b)),
                      ]),
                      _Row('Bubble colours', [
                        _own(style.bubbles == null, () => set(style.withBubbles(null)), _Mini(style.withBubbles(null).withBackground(null), b)),
                        for (final BubbleColours c in [...Tint.values, ...Look.values])
                          if (c != style.look)
                            _Tile(c.title, chosen: style.bubbles == c, onTap: () => set(style.withBubbles(c)), child: _Mini(style.withBubbles(c), b)),
                      ]),
                      _Row('Bubble shape', [
                        _own(style.shape == null, () => set(style.withShape(null)), _Mini(style.withShape(null), b)),
                        for (final shape in Shape.values)
                          _Tile(shape.title, chosen: style.shape == shape, onTap: () => set(style.withShape(shape)), child: _Mini(style.withShape(shape), b)),
                      ]),
                      _Row('Background', [
                        _own(style.background == null, () => set(style.withBackground(null)), _Mini(style.withBackground(null), b)),
                        for (final Backdrop d in [...Scene.values, ...Look.values])
                          if (d != style.look)
                            // Classic has none.
                            _Tile(d == Look.classic ? 'Plain' : d.title,
                                chosen: style.background == d, onTap: () => set(style.withBackground(d)), child: _Mini(style.withBackground(d), b)),
                      ]),
                      _Row('Font', [
                        _own(style.lettering == null, () => set(style.withLettering(null)), _Letters(style.withLettering(null), b)),
                        for (final font in Lettering.values)
                          _Tile(font.title, chosen: style.lettering == font, onTap: () => set(style.withLettering(font)), child: _Letters(style.withLettering(font), b)),
                      ]),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static Widget _own(bool chosen, VoidCallback onTap, Widget child) => _Tile('The theme\'s', chosen: chosen, onTap: onTap, child: child);
}

/// Some to choose from, side by side.
class _Row extends StatelessWidget {
  const _Row(this.title, this.tiles);
  final String title;
  final List<Widget> tiles;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
          child: Semantics(header: true, child: Text(title, style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary))),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 10, children: tiles),
        ),
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile(this.title, {required this.chosen, required this.onTap, required this.child});
  final String title;
  final bool chosen;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      button: true,
      selected: chosen,
      label: title,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 92,
          child: Column(
            spacing: 6,
            children: [
              Container(
                height: 72,
                foregroundDecoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: chosen ? scheme.primary : scheme.outlineVariant, width: chosen ? 3 : 1),
                ),
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(12)),
                child: child,
              ),
              Text(title,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(fontWeight: chosen ? FontWeight.bold : null)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Two bubbles without words.
class _Mini extends StatelessWidget {
  const _Mini(this.style, this.brightness);
  final Style style;
  final Brightness brightness;

  @override
  Widget build(BuildContext context) => Theme(
        data: appTheme(style, brightness),
        child: Builder(builder: (context) {
          final chat = ChatLook.of(context);
          Widget bubble(double width, {required bool mine}) => Align(
                alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(width: width, height: 22, decoration: chat.bubble(mine: mine, last: true)),
              );
          return ColoredBox(
            color: Theme.of(context).colorScheme.surface,
            child: ChatBackground(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  spacing: 6,
                  children: [bubble(46, mine: false), bubble(38, mine: true)],
                ),
              ),
            ),
          );
        }),
      );
}

class _Letters extends StatelessWidget {
  const _Letters(this.style, this.brightness);
  final Style style;
  final Brightness brightness;

  @override
  Widget build(BuildContext context) => Theme(
        data: appTheme(style, brightness),
        child: Builder(builder: (context) {
          final chat = ChatLook.of(context);
          return ColoredBox(color: chat.theirs, child: Center(child: Text('Aa', style: chat.text(chat.onTheirs).copyWith(fontSize: 26))));
        }),
      );
}

class _Preview extends StatelessWidget {
  const _Preview(this.style);
  final Style style;

  @override
  Widget build(BuildContext context) => Theme(
        data: appTheme(style, Theme.of(context).brightness),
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
              side: BorderSide(color: theme.colorScheme.outlineVariant),
            ),
            child: ExcludeSemantics(
              child: ChatBackground(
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
            ),
          );
        }),
      );
}
