import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../chat/client.dart';
import '../chat/shared_theme.dart';
import '../chat/state.dart';
import 'forward_screen.dart';
import 'looks.dart';
import 'theme.dart';

/// The ready themes and the user's own, with a few messages to see one in. For
/// all chats, with light or dark, or for one of them.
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
    final mine = chosen?.own.where((o) => o.style == style).firstOrNull;
    void edit(OwnTheme? theme) => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => ThemeEditor(
              style: style,
              name: theme?.name ?? ChosenLook.freeName(chosen?.own ?? const []),
              save: (now) {
                final looks = ref.read(lookProvider.notifier);
                return theme == null ? looks.add(now, chat: chat?.key) : looks.change(theme, now);
              },
            )));
    void set(Style? style) => ref.read(lookProvider.notifier).set(style, chat: chat?.key);
    return Scaffold(
      appBar: AppBar(title: Text(chat == null ? 'Theme' : 'Theme with ${chat.title}')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Column(
              children: [
                // It stays in sight.
                Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 8), child: ThemePreview(style)),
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
                          title: const Text('A theme of its own'),
                          subtitle: const Text('When it is off, this chat has the same theme as all others.'),
                          value: own != null,
                          onChanged: (on) => set(on ? style : null),
                        ),
                      _Row('Themes', [
                        for (final look in Look.values)
                          _Tile(look.title, chosen: style == Style(look: look), onTap: () => set(Style(look: look)), child: _Mini(Style(look: look), b)),
                        for (final o in chosen?.own ?? const <OwnTheme>[])
                          _Tile(o.name, chosen: style == o.style, onTap: () => set(o.style), child: _Mini(o.style, b)),
                        _Tile('New', chosen: false, onTap: () => edit(null), child: const Center(child: Icon(Icons.add))),
                      ]),
                      if (mine != null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                          child: Row(
                            children: [
                              Expanded(child: Text(mine.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium)),
                              if (ref.watch(chatProvider) case final client?)
                                IconButton(onPressed: () => _share(context, client, mine), tooltip: 'Share', icon: const Icon(Icons.share_outlined)),
                              IconButton(onPressed: () => edit(mine), tooltip: 'Edit', icon: const Icon(Icons.edit_outlined)),
                              IconButton(onPressed: () => _remove(context, ref, mine), tooltip: 'Delete', icon: const Icon(Icons.delete_outlined)),
                            ],
                          ),
                        ),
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

  static Future<void> _share(BuildContext context, ChatClient client, OwnTheme theme) async {
    final messenger = ScaffoldMessenger.of(context);
    final to = await choosePerson(context, client, 'Send ${theme.name} to');
    if (to == null) return;
    client.send(to.address, theme.style.shared(theme.name).message);
    messenger.showSnackBar(SnackBar(behavior: SnackBarBehavior.floating, content: Text('Sent to ${to.title}')));
  }

  static Future<void> _remove(BuildContext context, WidgetRef ref, OwnTheme theme) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${theme.name}?'),
        content: Text('Where you use it, ${theme.style.look.title} comes instead.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Delete')),
        ],
      ),
    );
    if (sure == true) await ref.read(lookProvider.notifier).remove(theme);
  }
}

/// A theme of the user's own, put together from parts.
class ThemeEditor extends StatefulWidget {
  const ThemeEditor({super.key, required this.style, required this.name, required this.save});

  /// What to begin with.
  final Style style;
  final String name;
  final Future<void> Function(OwnTheme) save;

  @override
  State<ThemeEditor> createState() => _ThemeEditorState();
}

class _ThemeEditorState extends State<ThemeEditor> {
  late Style _style = _whole(widget.style);
  late final _name = TextEditingController(text: widget.name);

  /// Every part said, so that none changes along with another.
  static Style _whole(Style s) {
    final look = appTheme(s, Brightness.light).extension<ChatLook>()!;
    double off(Shape shape) => (shape.radius - look.radius).abs();
    return Style(
      look: s.look,
      bubbles: s.bubbles ?? s.look,
      background: s.background ?? s.look,
      motif: look.pattern,
      shape: s.shape ?? (look.tail ? Shape.tailed : Shape.values.where((x) => !x.tail).reduce((a, b) => off(b) < off(a) ? b : a)),
      lettering: s.lettering ?? look.lettering,
    );
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    widget.save((name: name.isEmpty ? widget.name : name, style: _style));
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final b = Theme.of(context).brightness;
    Widget tile(String title, Style style, {bool letters = false, bool bars = false}) => _Tile(
          title,
          chosen: style == _style,
          onTap: () => setState(() => _style = style),
          child: letters ? _Letters(style, b) : bars ? _Bars(style, b) : _Mini(style, b),
        );
    return Scaffold(
      appBar: AppBar(
        title: const Text('Your own theme'),
        actions: [Padding(padding: const EdgeInsets.only(right: 12), child: FilledButton(onPressed: _save, child: const Text('Save')))],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Column(
              children: [
                Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 8), child: ThemePreview(_style)),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.only(bottom: 24),
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                        child: TextField(
                          controller: _name,
                          maxLength: SharedTheme.longestName,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: const InputDecoration(labelText: 'Name', border: OutlineInputBorder(), counterText: ''),
                        ),
                      ),
                      _Row('Bubble colours', [
                        for (final BubbleColours c in [...Look.values, ...Tint.values]) tile(c.title, _style.copyWith(bubbles: c)),
                      ]),
                      _Row('Bubble shape', [for (final s in Shape.values) tile(s.title, _style.copyWith(shape: s))]),
                      _Row('Background colours', [
                        // Classic has none.
                        for (final Backdrop d in [...Look.values, ...Scene.values]) tile(d == Look.classic ? 'Plain' : d.title, _style.copyWith(background: d)),
                      ]),
                      _Row('Motif', [for (final p in Pattern.values) tile(p.title, _style.copyWith(motif: p))]),
                      _Row('Font', [for (final f in Lettering.values) tile(f.title, _style.copyWith(lettering: f), letters: true)]),
                      _Row('Buttons and bars', [for (final l in Look.values) tile(l.title, _style.copyWith(look: l), bars: true)]),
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
}

/// A bar and a button.
class _Bars extends StatelessWidget {
  const _Bars(this.style, this.brightness);
  final Style style;
  final Brightness brightness;

  @override
  Widget build(BuildContext context) {
    final scheme = appTheme(style, brightness).colorScheme;
    return ColoredBox(
      color: scheme.surface,
      child: Column(
        children: [
          Container(height: 20, color: scheme.surfaceContainerHighest),
          Expanded(child: Center(child: Container(width: 44, height: 20, decoration: BoxDecoration(color: scheme.primary, borderRadius: BorderRadius.circular(10))))),
        ],
      ),
    );
  }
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

/// A few messages as they look with [style].
class ThemePreview extends StatelessWidget {
  const ThemePreview(this.style, {super.key});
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
