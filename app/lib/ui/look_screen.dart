import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/models.dart';
import '../chat/client.dart';
import '../chat/shared_theme.dart';
import '../chat/state.dart';
import '../chat/store.dart' show Contact;
import '../emoji/emoji.dart';
import '../state.dart';
import 'emoji_picker.dart';
import 'forward_screen.dart';
import 'looks.dart';
import 'matches.dart';
import 'theme.dart';
import '../words/tr.dart';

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
    // One of the user's own, that begins as the chosen one.
    void make() => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => ThemeEditor(
              style: style,
              name: ChosenLook.freeName(chosen?.own ?? const []),
              save: (now) => ref.read(lookProvider.notifier).add(now, chat: chat?.key),
            )));
    void set(Style? style) => ref.read(lookProvider.notifier).set(style, chat: chat?.key);
    // Only here, and not on the list. One can be put there later.
    void edit() => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => ThemeEditor.here(style: style, title: chat == null ? tr('Theme') : tr('Theme with {0}', [chat.title]), save: (now) async => set(now.style))));
    // One that was made here and isn't on the list would be lost.
    void change(Style? now) {
      set(now);
      if (style.ready || mine != null || now == style) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          behavior: SnackBarBehavior.floating,
          persist: false,
          content: Text(tr('Theme changed')),
          action: SnackBarAction(label: tr('Undo'), onPressed: () => set(style)),
        ));
    }

    // Any can be sent, also one that is not on the list.
    Widget share(String name) => switch (ref.watch(chatProvider)) {
          final client? => IconButton(
              onPressed: () => unawaited(_share(context, client, (name: name, style: style), here: client.people.where((p) => p.address == chat?.key).firstOrNull)),
              tooltip: tr('Share'),
              icon: const Icon(Icons.share_outlined),
            ),
          _ => const SizedBox.shrink(),
        };
    return Scaffold(
      appBar: AppBar(title: Text(chat == null ? tr('Theme') : tr('Theme with {0}', [chat.title]))),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Column(
              children: [
                // It stays in sight.
                Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 8), child: ThemePreview(style)),
                if (mine != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: [
                        Expanded(child: Text(mine.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium)),
                        share(mine.name),
                        IconButton(onPressed: () => unawaited(removeThemes(context, ref, {mine})), tooltip: tr('Delete'), icon: const Icon(Icons.delete_outlined)),
                        const SizedBox(width: 4),
                        FilledButton.tonalIcon(onPressed: chat == null ? () => editTheme(context, ref, mine) : edit, icon: const Icon(Icons.edit_outlined), label: Text(tr('Edit'))),
                      ],
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      children: [
                        if (!style.ready)
                          TextButton.icon(
                            onPressed: () => unawaited(_keep(context, ref, style)),
                            icon: const Icon(Icons.bookmark_add_outlined),
                            label: Text(tr('Add to my themes')),
                          ),
                        share(style.look.title),
                        FilledButton.tonalIcon(onPressed: edit, icon: const Icon(Icons.edit_outlined), label: Text(tr('Edit'))),
                      ],
                    ),
                  ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.only(bottom: 24),
                    children: [
                      if (chat == null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                          child: SegmentedButton<ThemeMode>(
                            segments: [
                              ButtonSegment(value: ThemeMode.system, label: Text(tr('System'))),
                              ButtonSegment(value: ThemeMode.light, label: Text(tr('Light')), icon: Icon(Icons.light_mode_outlined)),
                              ButtonSegment(value: ThemeMode.dark, label: Text(tr('Dark')), icon: Icon(Icons.dark_mode_outlined)),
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
                          title: Text(tr('A theme of its own')),
                          subtitle: Text(tr('When it is off, this chat has the same theme as all others.')),
                          value: own != null,
                          onChanged: (on) => on ? set(style) : change(null),
                        ),
                      _Grid(title: tr('Ready themes'), [
                        for (final look in Look.values)
                          _Tile(look.title, chosen: style == Style(look: look), onTap: () => change(Style(look: look)), child: _Mini(Style(look: look), b)),
                      ]),
                      _Grid(
                        title: tr('My themes'),
                        action: (chosen?.own.isEmpty ?? true)
                            ? null
                            : TextButton(
                                onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const MyThemesScreen())),
                                child: Text(tr('Manage')),
                              ),
                        [
                          _Tile(tr('New'), chosen: false, onTap: make, child: const Center(child: Icon(Icons.add))),
                          if (mine == null && !style.ready) _Tile(tr('This one'), chosen: true, onTap: () {}, child: _Mini(style, b)),
                          for (final o in chosen?.own ?? const <OwnTheme>[])
                            _Tile(o.name, chosen: style == o.style, onTap: () => change(o.style), child: _Mini(o.style, b)),
                        ],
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

  /// Puts it on the user's list, under a name they choose.
  static Future<void> _keep(BuildContext context, WidgetRef ref, Style style) async {
    final free = ChosenLook.freeName(ref.read(lookProvider).value?.own ?? const []);
    var name = free;
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Add to my themes')),
        content: TextFormField(
          initialValue: free,
          autofocus: true,
          maxLength: SharedTheme.longestName,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(labelText: tr('Name'), counterText: ''),
          onChanged: (now) => name = now.trim(),
          onFieldSubmitted: (_) => Navigator.of(context).pop(true),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(tr('Add'))),
        ],
      ),
    );
    if (sure != true || !context.mounted) return;
    await ref.read(lookProvider.notifier).add((name: name.isEmpty ? free : name, style: style), choose: false);
  }

  /// [here]: whose chat this is about, if a person's or a group's.
  static Future<void> _share(BuildContext context, ChatClient client, OwnTheme theme, {Contact? here}) async {
    final messenger = ScaffoldMessenger.of(context);
    var to = here;
    if (here != null) {
      final send = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(tr('Send {0} to {1}?', [theme.name, here.title])),
          content: Text(tr('They see how it looks, and choose whether to use it.')),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('Someone else'))),
            FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(tr('Send'))),
          ],
        ),
      );
      if (send == null || !context.mounted) return;
      if (!send) to = null;
    }
    to ??= await choosePerson(context, client, tr('Send {0} to', [theme.name]));
    if (to == null) return;
    client.send(to.address, theme.style.shared(theme.name).message);
    messenger.showSnackBar(SnackBar(behavior: SnackBarBehavior.floating, content: Text(tr('Sent to {0}', [to.title]))));
  }
}

/// Changes one of the user's own, wherever it is used.
void editTheme(BuildContext context, WidgetRef ref, OwnTheme theme) => Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => ThemeEditor(style: theme.style, name: theme.name, save: (now) => ref.read(lookProvider.notifier).change(theme, now))));

/// Takes themes off the user's list, when they are sure. Says whether.
Future<bool> removeThemes(BuildContext context, WidgetRef ref, Set<OwnTheme> themes) async {
  final sure = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(themes.length == 1 ? tr('Delete {0}?', [themes.single.name]) : tr('Delete {0} themes?', [themes.length])),
      content: Text(tr('Chats that use it keep looking the way they do.')),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('Cancel'))),
        FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(tr('Delete'))),
      ],
    ),
  );
  if (sure != true) return false;
  await ref.read(lookProvider.notifier).remove(themes);
  return true;
}

/// The user's list of themes: where each is used, to edit, and some to delete at once.
class MyThemesScreen extends ConsumerStatefulWidget {
  const MyThemesScreen({super.key});

  @override
  ConsumerState<MyThemesScreen> createState() => _MyThemesScreenState();
}

class _MyThemesScreenState extends ConsumerState<MyThemesScreen> {
  final _ticked = <OwnTheme>{};

  /// 'Used for all chats, Home'.
  String _used(Chosen chosen, Style style) {
    final sessions = ref.watch(boardProvider).board?.sessions ?? const <Session>[];
    final people = ref.watch(chatProvider)?.people;
    String title(String key) =>
        sessions.where((s) => s.name == key).firstOrNull?.title ?? people?.where((p) => p.address == key).firstOrNull?.title ?? key.split('@').first;
    final all = [
      if (chosen.style == style) tr('all chats'),
      for (final MapEntry(:key, :value) in chosen.chats.entries)
        if (value == style) title(key),
    ];
    return all.isEmpty ? tr('Not used') : tr('Used for {0}', [all.join(', ')]);
  }

  @override
  Widget build(BuildContext context) {
    final chosen = ref.watch(lookProvider).value;
    final own = chosen?.own ?? const <OwnTheme>[];
    // Another device can have changed the list.
    final ticked = _ticked.intersection(own.toSet());
    void tick(OwnTheme o) => setState(() => _ticked.remove(o) || _ticked.add(o));
    final every = own.isNotEmpty && ticked.length == own.length;
    return Scaffold(
      appBar: AppBar(
        title: Text(ticked.isEmpty ? tr('My themes') : tr('{0} chosen', [ticked.length])),
        actions: [
          IconButton(
            onPressed: own.isEmpty ? null : () => setState(() => every ? _ticked.clear() : _ticked.addAll(own)),
            tooltip: every ? tr('Choose none') : tr('Choose all'),
            icon: Icon(every ? Icons.deselect : Icons.select_all),
          ),
          IconButton(
            onPressed: ticked.isEmpty
                ? null
                : () async {
                    if (await removeThemes(context, ref, ticked) && mounted) setState(_ticked.clear);
                  },
            tooltip: tr('Delete'),
            icon: const Icon(Icons.delete_outlined),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: own.isEmpty
                ? Center(child: Text(tr('No themes of your own.')))
                : ListView(
                    children: [
                      for (final o in own)
                        ListTile(
                          onTap: () => tick(o),
                          contentPadding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
                          leading: ExcludeSemantics(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: SizedBox(width: 92, height: 72, child: _Mini(o.style, Theme.of(context).brightness)),
                            ),
                          ),
                          title: Text(o.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text(_used(chosen!, o.style), maxLines: 2, overflow: TextOverflow.ellipsis),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(onPressed: () => editTheme(context, ref, o), tooltip: tr('Edit {0}', [o.name]), icon: const Icon(Icons.edit_outlined)),
                              Checkbox(value: ticked.contains(o), onChanged: (_) => tick(o), semanticLabel: tr('Choose {0}', [o.name])),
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

/// A theme of the user's own, put together from parts.
class ThemeEditor extends StatefulWidget {
  const ThemeEditor({super.key, required this.style, required this.name, required this.save}) : title = null;

  /// One without a name, for where it was opened.
  const ThemeEditor.here({super.key, required this.style, required String this.title, required this.save}) : name = '';
  final String? title;

  /// What to begin with.
  final Style style;
  final String name;
  final Future<void> Function(OwnTheme) save;

  @override
  State<ThemeEditor> createState() => _ThemeEditorState();
}

class _ThemeEditorState extends State<ThemeEditor> {
  late Style _style = _whole(widget.style);
  String _part = tr('Bubbles');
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

  /// Those that are the motif.
  List<String> get _emojis => switch (_style.motif) { final Emojis e => e.all, _ => const [] };

  Future<void> _addEmoji() async {
    final emoji = await pickEmoji(context);
    if (emoji == null || !mounted) return;
    setState(() => _style = _style.copyWith(motif: Emojis({..._emojis, emoji})));
  }

  void _removeEmoji(String emoji) {
    final left = [..._emojis]..remove(emoji);
    setState(() => _style = _style.copyWith(motif: left.isEmpty ? Pattern.none : Emojis(left)));
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    // Untouched, it is still the one it was.
    widget.save((name: name.isEmpty ? widget.name : name, style: _style == _whole(widget.style) ? widget.style : _style));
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
    Widget bubbles(BubbleColours c) => tile(c.title, _style.copyWith(bubbles: c));
    // Classic has no background.
    Widget background(Backdrop d) => tile(d == Look.classic ? tr('Plain') : d.title, _style.copyWith(background: d));
    // What suits the other colours, for the two parts with colours.
    final suits = switch (_part) {
      'Bubbles' => bubblesFor(_style.background!).map(bubbles),
      'Background' => backdropsFor(_style.bubbles!).map(background),
      _ => const <Widget>[],
    };
    final parts = <String, List<Widget> Function()>{
      'Bubbles': () => [...Look.values.map(bubbles), ...Tint.values.map(bubbles)],
      'Shape': () => [for (final x in Shape.values) tile(x.title, _style.copyWith(shape: x))],
      'Background': () => [...Look.values.map(background), ...Scene.values.map(background)],
      'Motif': () => [for (final p in Pattern.values) tile(p.title, _style.copyWith(motif: p))],
      'Font': () => [for (final f in Lettering.values) tile(f.title, _style.copyWith(lettering: f), letters: true)],
      'Buttons and bars': () => [for (final l in Look.values) tile(l.title, _style.copyWith(look: l), bars: true)],
    };
    return Scaffold(
      appBar: AppBar(
        title: widget.title != null ? Text(widget.title!) : TextField(
          controller: _name,
          maxLength: SharedTheme.longestName,
          textCapitalization: TextCapitalization.sentences,
          textAlignVertical: TextAlignVertical.center,
          decoration: InputDecoration(
            hintText: tr('Name'),
            isDense: true,
            contentPadding: EdgeInsets.symmetric(vertical: 8),
            counterText: '',
            suffixIcon: Icon(Icons.edit_outlined, size: 18),
          ),
        ),
        actions: [Padding(padding: const EdgeInsets.only(right: 12), child: FilledButton(onPressed: _save, child: Text(widget.title == null ? tr('Save') : tr('Set'))))],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Column(
              children: [
                Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 8), child: ThemePreview(_style)),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Wrap(
                    spacing: 8,
                    children: [
                      for (final part in parts.keys)
                        ChoiceChip(label: Text(part), showCheckmark: false, selected: part == _part, onSelected: (_) => setState(() => _part = part)),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    // Each begins at the top.
                    key: ValueKey(_part),
                    padding: const EdgeInsets.only(top: 8, bottom: 24),
                    children: [
                      if (_part == 'Motif')
                        _Grid(title: tr('Any emojis, up to {0}', [Emojis.most]), [
                          for (final e in _emojis)
                            _Tile(tr('Remove'), label: tr('Remove {0}', [emojiNames[e] ?? e]), chosen: true, onTap: () => _removeEmoji(e), child: Center(child: Text(e, style: const TextStyle(fontSize: 30), textScaler: TextScaler.noScaling))),
                          if (_emojis.length < Emojis.most)
                            _Tile(_emojis.isEmpty ? tr('Choose') : tr('Add'), label: tr('Add an emoji'), chosen: false, onTap: () => unawaited(_addEmoji()), child: const Center(child: Icon(Icons.add_reaction_outlined))),
                        ]),
                      if (suits.isNotEmpty) _Grid(title: _part == 'Bubbles' ? tr('Goes well with the background') : tr('Goes well with the bubbles'), [...suits]),
                      _Grid(title: suits.isNotEmpty ? tr('All') : _part == 'Motif' ? tr('Drawn for Dispatch') : null, parts[_part]!()),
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

/// Some to choose from, as many beside each other as fit.
class _Grid extends StatelessWidget {
  const _Grid(this.tiles, {this.title, this.action});
  final List<Widget> tiles;
  final String? title;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title case final title?)
          Padding(
            padding: EdgeInsets.fromLTRB(16, action == null ? 20 : 8, action == null ? 16 : 4, action == null ? 8 : 0),
            child: Row(
              children: [
                Expanded(child: Semantics(header: true, child: Text(title, style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary)))),
                ?action,
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: LayoutBuilder(builder: (context, box) {
            const gap = 10.0;
            final across = ((box.maxWidth + gap) / (78 + gap)).floor().clamp(1, 6);
            final width = ((box.maxWidth + gap) / across - gap).floorToDouble();
            return Wrap(spacing: gap, runSpacing: 12, children: [for (final tile in tiles) SizedBox(width: width, child: tile)]);
          }),
        ),
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile(this.title, {this.label, required this.chosen, required this.onTap, required this.child});
  final String title;

  /// For a screen reader, when the title is not enough.
  final String? label;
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
      label: label ?? title,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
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

/// A chat as it looks with [style]: a bar, some messages, buttons, and where to write.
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
          Widget pill(String text, Color color, Color ink) => Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: ShapeDecoration(color: color, shape: const StadiumBorder()),
                child: Text(text, style: theme.textTheme.labelMedium?.copyWith(color: ink)),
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
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        color: theme.colorScheme.surfaceContainer,
                        padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
                        child: Row(
                          spacing: 8,
                          children: [
                            CircleAvatar(
                              radius: 12,
                              backgroundColor: theme.colorScheme.primaryContainer,
                              child: Icon(Icons.person, size: 16, color: theme.colorScheme.onPrimaryContainer),
                            ),
                            Expanded(child: Text('Ana', style: theme.textTheme.titleSmall)),
                            pill(tr('Look'), theme.colorScheme.secondaryContainer, theme.colorScheme.onSecondaryContainer),
                            pill(tr('Play'), theme.colorScheme.primary, theme.colorScheme.onPrimary),
                          ],
                        ),
                      ),
                      Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 8), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      said(tr('The build is ready'), last: false),
                      said(tr('Shall I send it?')),
                      said(tr('Yes please 🎉'), mine: true),
                      ])),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 8, 8),
                        child: Row(
                          spacing: 8,
                          children: [
                            Expanded(
                              child: Container(
                                height: 32,
                                alignment: Alignment.centerLeft,
                                padding: const EdgeInsets.symmetric(horizontal: 14),
                                decoration: BoxDecoration(
                                  color: chat.background.isEmpty ? null : theme.colorScheme.surface,
                                  border: Border.all(color: theme.colorScheme.outline),
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: Text(tr('Message'), style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                              ),
                            ),
                            CircleAvatar(
                              radius: 16,
                              backgroundColor: theme.colorScheme.primary,
                              child: Icon(Icons.arrow_upward, size: 18, color: theme.colorScheme.onPrimary),
                            ),
                          ],
                        ),
                      ),
                    ],
                ),
              ),
            ),
          );
        }),
      );
}
