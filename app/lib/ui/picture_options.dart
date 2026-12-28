import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../chat/client.dart';
import '../chat/picture_menu.dart';
import '../words/tr.dart';

/// Opens the models and LoRAs of the picture bot. What is chosen counts at
/// once.
Future<void> pickPictureOptions(BuildContext context, ChatClient client, String chat) => showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (_) => PictureOptionsSheet(client: client, chat: chat),
    );

List<(String, (int, int))> get _sizes => [(tr('Square'), (1024, 1024)), (tr('Portrait'), (832, 1216)), (tr('Landscape'), (1216, 832))];

/// After how many steps.
const _previews = [1, 2, 5, 10];

class PictureOptionsSheet extends StatefulWidget {
  const PictureOptionsSheet({super.key, required this.client, required this.chat});
  final ChatClient client;
  final String chat;

  @override
  State<PictureOptionsSheet> createState() => _PictureOptionsSheetState();
}

class _PictureOptionsSheetState extends State<PictureOptionsSheet> {
  late PictureKind _kind = widget.client.nextPicture(widget.chat);
  late final _steps = TextEditingController(text: '${_now.steps ?? ''}');
  late final _seed = TextEditingController(text: '${_now.seed ?? ''}');
  bool _asking = false, _silent = false;

  PictureOptions get _now => widget.client.pictureOptions(widget.chat, _kind);

  /// Also without a picture yet: "Same seed" below one takes these.
  void _pick(PictureKind kind) {
    setState(() {
      _kind = kind;
      _steps.text = '${_now.steps ?? ''}';
      _seed.text = '${_now.seed ?? ''}';
    });
    widget.client.setEditsPictures(widget.chat, kind == PictureKind.edit);
  }

  void _set(PictureOptions options) => widget.client.setPictureOptions(widget.chat, _kind, options);

  @override
  void initState() {
    super.initState();
    unawaited(_ask());
  }

  @override
  void dispose() {
    _steps.dispose();
    _seed.dispose();
    super.dispose();
  }

  Future<void> _ask() async {
    _asking = true;
    final answered = await widget.client.askPictureMenu(widget.chat);
    if (mounted) {
      setState(() {
        _asking = false;
        _silent = !answered;
      });
    }
  }

  /// A model has its own LoRAs: those it doesn't have go.
  void _model(PictureMenu menu, String? name) => _set(_now.withModel(name).fitting(menu, _kind, hidden: _hidden));
  bool get _hidden => widget.client.showsHiddenLoras(widget.chat);

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: widget.client, builder: (context, _) => _sheet(context));

  Widget _sheet(BuildContext context) {
    final menu = widget.client.pictureMenu(widget.chat);
    final now = _now;
    final theme = Theme.of(context);
    final models = menu?.of(_kind) ?? const [];
    final usual = models.where((m) => m.usual.contains(_kind)).firstOrNull ?? models.firstOrNull;
    final model = now.model == null ? usual : models.where((m) => m.name == now.model).firstOrNull;
    final loras = menu == null ? const <PictureLora>[] : now.lorasIn(menu, _kind, hidden: _hidden);
    final few = loras.length <= 8; // all of them fit here
    final arranges = menu != null && (menu.adds || menu.arranges && now.lorasIn(menu, _kind, hidden: true).isNotEmpty);
    Widget title(String text) => Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 4),
          child: Semantics(header: true, child: Text(text, style: theme.textTheme.titleSmall)),
        );
    Widget choices(List<(String, bool, VoidCallback)> all) => Wrap(
          spacing: 8,
          children: [for (final (label, on, choose) in all) ChoiceChip(label: Text(label), selected: on, onSelected: (_) => choose())],
        );
    return Padding(
      // Above the keyboard.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 8,
                    children: [
                      for (final (kind, label) in [(PictureKind.fresh, tr('New pictures')), (PictureKind.edit, tr('Editing pictures'))])
                        ChoiceChip(label: Text(label), selected: kind == _kind, onSelected: (_) => _pick(kind)),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: now.isEmpty
                      ? null
                      : () {
                          _steps.clear();
                          _seed.clear();
                          _set(const PictureOptions());
                        },
                  child: Text(tr('Reset')),
                ),
              ],
            ),
            if (_asking)
              Padding(padding: EdgeInsets.symmetric(vertical: 8), child: LinearProgressIndicator(semanticsLabel: tr('Loading')))
            else if (_silent)
              Row(
                children: [
                  Expanded(child: Text(menu == null ? tr('The bot isn\'t answering.') : tr('The bot isn\'t answering. Showing its last list.'))),
                  TextButton(onPressed: () => setState(() => unawaited(_ask())), child: Text(tr('Try again'))),
                ],
              )
            else if (menu != null && !menu.ready)
              Text('${menu.worker.isEmpty ? tr('The image computer is off.') : tr('The {0} is off.', [menu.worker])}${menu.models.isEmpty ? '' : ' ${tr('Showing its last list.')}'}'),
            if (models.isNotEmpty) ...[
              title(tr('Model')),
              choices([
                (tr('Default ({0})', [usual!.label]), now.model == null, () => _model(menu!, null)),
                for (final m in models) (m.label, now.model == m.name, () => _model(menu!, m.name)),
                if (models.length > 1) (tr('Compare all'), now.model == PictureOptions.all, () => _model(menu!, PictureOptions.all)),
              ]),
            ],
            if (loras.isNotEmpty || arranges) ...[
              title(tr('LoRAs')),
              for (final l in loras)
                if (few || now.loras.containsKey(l.name)) _lora(l, now.loras[l.name]),
              if (!few || arranges)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: OutlinedButton.icon(
                    onPressed: () => unawaited(showLoras(context, widget.client, widget.chat, _kind)),
                    icon: Icon(few ? Icons.tune : Icons.add),
                    label: Text(few ? tr('Manage LoRAs') : tr('Add LoRAs ({0})', [loras.length])),
                  ),
                ),
            ],
            title(tr('Size')),
            choices([
              (tr('Default'), now.size == null, () => _set(_now.withSize(null))),
              for (final (name, size) in _sizes) (name, now.size == size, () => _set(_now.withSize(size))),
            ]),
            if (menu != null && menu.previews) ...[
              title(tr('Live preview')),
              choices([
                (tr('Off'), now.preview == null, () => _set(_now.withPreview(null))),
                for (final n in _previews)
                  (n == 1 ? tr('Every step') : tr('Every {0} steps', [n]), now.preview == n, () => _set(_now.withPreview(n))),
              ]),
              Padding(padding: const EdgeInsets.only(top: 4), child: Text(tr('More previews take longer.'), style: theme.textTheme.bodySmall)),
            ],
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [
                Expanded(
                  child: _number(_steps, tr('Steps'), model?.steps == null ? tr('Default') : tr('Default: {0}', [model!.steps]), 3,
                      (n) => _set(_now.withSteps(n == null || n < 1 ? null : min(n, 200)))),
                ),
                Expanded(
                  child: _number(_seed, tr('Seed (next picture only)'), tr('Random'), 10, (n) => _set(_now.withSeed(n == null ? null : min(n, 0xFFFFFFFF)))),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _number(TextEditingController text, String label, String hint, int digits, void Function(int?) set) => TextField(
        controller: text,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(digits)],
        decoration: InputDecoration(
            labelText: label, hintText: hint, floatingLabelBehavior: FloatingLabelBehavior.always, border: const OutlineInputBorder(), isDense: true),
        onChanged: (s) => set(int.tryParse(s)),
      );

  Widget _lora(PictureLora l, double? strength) => Column(
        children: [
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            dense: true,
            value: strength != null,
            title: Text(l.label),
            subtitle: strength == null || l.words.isEmpty ? null : Text(tr('Trigger words: {0}', [l.words])),
            secondary: strength == null ? null : Text(strengthWords(strength)),
            onChanged: (on) => _set(_now.withLora(l.name, on! ? l.strength.clamp(0, 1.5) : null)),
          ),
          if (strength != null)
            Slider(
              value: strength.clamp(0, 1.5),
              max: 1.5,
              divisions: 30,
              label: strengthWords(strength),
              semanticFormatterCallback: (v) => tr('{0}, strength {1}', [l.label, strengthWords(v)]),
              onChanged: (v) => _set(_now.withLora(l.name, (v * 20).round() / 20)),
            ),
        ],
      );
}

/// Those of the chosen model to choose from, or without [kind] all there are,
/// to manage them.
Future<void> showLoras(BuildContext context, ChatClient client, String chat, [PictureKind? kind]) => showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (_) => LoraSheet(client: client, chat: chat, kind: kind),
    );

/// All LoRAs of the model, to search and choose from. Without [kind] those of
/// all models, and nothing to choose.
class LoraSheet extends StatefulWidget {
  const LoraSheet({super.key, required this.client, required this.chat, required this.kind});
  final ChatClient client;
  final String chat;
  final PictureKind? kind;

  @override
  State<LoraSheet> createState() => _LoraSheetState();
}

class _LoraSheetState extends State<LoraSheet> {
  final _search = TextEditingController();

  /// Null for all groups.
  String? _group;

  /// Only those of this model, when there is nothing to choose. Null for all.
  String? _model;

  /// The picture options have asked already.
  late bool _asking = widget.kind == null;
  bool _silent = false;

  @override
  void initState() {
    super.initState();
    if (_asking) unawaited(_ask());
  }

  Future<void> _ask() async {
    final answered = await widget.client.askPictureMenu(widget.chat);
    if (!mounted) return;
    setState(() {
      _asking = false;
      _silent = !answered;
    });
  }

  /// Puts the hidden ones on the list, or away again.
  void _turn() {
    final on = !widget.client.showsHiddenLoras(widget.chat);
    unawaited(HapticFeedback.mediumImpact());
    widget.client.showHiddenLoras(widget.chat, on);
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([widget.client, _search]),
        builder: (context, _) {
          final theme = Theme.of(context);
          final menu = widget.client.pictureMenu(widget.chat);
          final kind = widget.kind;
          final now = kind == null ? const PictureOptions() : widget.client.pictureOptions(widget.chat, kind);
          final on = {if (kind == null && menu != null) for (final (l, models) in menu.loras) l.name: models};
          final hidden = widget.client.showsHiddenLoras(widget.chat);
          final models = [
            if (kind == null && menu != null)
              for (final m in menu.models)
                if (m.loras.any((l) => hidden || !l.place.hidden)) m,
          ];
          final model = models.where((m) => m.name == _model).firstOrNull;
          final all = inGroups(menu == null
              ? const []
              : kind != null
                  ? now.lorasIn(menu, kind, hidden: hidden)
                  : [for (final l in model?.loras ?? menu.loras.map((l) => l.$1)) if (hidden || !l.place.hidden) l]);
          final group = all.any((g) => g.$1 == _group) ? _group : null;
          final found = [
            for (final (name, loras) in all)
              if (group == null || group == name)
                if (loras.where((l) => l.matches(_search.text)).toList() case final some when some.isNotEmpty) (name, some),
          ];
          return Padding(
            // Above the keyboard.
            padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
            // As high as it gets, also with little found: it must not jump.
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
                  child: Row(
                    children: [
                      Expanded(
                        // Not said anywhere on the screen, that is the point of it.
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onLongPress: (menu?.arranges ?? false) ? _turn : null,
                          child: Row(spacing: 8, children: [
                            Flexible(child: Text(now.loras.isEmpty ? tr('LoRAs') : tr('LoRAs, {0} selected', [now.loras.length]), style: theme.textTheme.titleLarge)),
                            if (hidden) Icon(Icons.visibility_outlined, size: 20, semanticLabel: tr('Sensitive LoRAs are shown')),
                          ]),
                        ),
                      ),
                      if (menu != null && menu.adds)
                        TextButton.icon(onPressed: () => _open(null, menu), icon: const Icon(Icons.add), label: Text(tr('Add'))),
                      TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Done'))),
                    ],
                  ),
                ),
                if (_asking)
                  Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 12), child: LinearProgressIndicator(semanticsLabel: tr('Loading')))
                else if (_silent || kind == null && menu != null && !menu.ready)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: Text(_silent
                        ? menu == null ? tr('The bot isn\'t answering.') : tr('The bot isn\'t answering. Showing its last list.')
                        : menu!.worker.isEmpty ? tr('The image computer is off.') : tr('The {0} is off.', [menu.worker])),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: TextField(
                    controller: _search,
                    autocorrect: false,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: tr('Search'),
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: _search.text.isEmpty
                          ? null
                          : IconButton(onPressed: _search.clear, tooltip: tr('Clear'), icon: const Icon(Icons.close)),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                if (models.length > 1)
                  _chips([
                    ChoiceChip(label: Text(tr('All models')), selected: model == null, onSelected: (_) => setState(() => _model = null)),
                    for (final m in models)
                      ChoiceChip(label: Text(m.label), selected: model == m, onSelected: (_) => setState(() => _model = m.name)),
                  ]),
                if (all.length > 1)
                  _chips([
                    ChoiceChip(label: Text(tr('All')), selected: group == null, onSelected: (_) => setState(() => _group = null)),
                    for (final (name, _) in all)
                      ChoiceChip(label: Text(loraGroupWords(name)), selected: group == name, onSelected: (_) => setState(() => _group = name)),
                  ]),
                Expanded(
                  child: found.isEmpty
                      ? Center(child: Text(tr('Nothing found.')))
                      : CustomScrollView(
                          slivers: [
                            for (final (name, loras) in found) ...[
                              if (all.length > 1)
                                SliverToBoxAdapter(
                                  child: Padding(
                                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                                    child: Semantics(
                                      header: true,
                                      child: Text(loraGroupWords(name), style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary)),
                                    ),
                                  ),
                                ),
                              SliverList.builder(itemCount: loras.length, itemBuilder: (_, i) => _row(loras[i], now, menu!, on[loras[i].name])),
                            ],
                            const SliverToBoxAdapter(child: SizedBox(height: 24)),
                          ],
                        ),
                ),
              ],
            ),
          );
        },
      );

  Widget _chips(List<Widget> chips) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Row(spacing: 8, children: chips),
      );

  void _open(PictureLora? l, PictureMenu menu) => showDialog<void>(
        context: context,
        builder: (_) => LoraDialog(l, client: widget.client, chat: widget.chat, groups: {
          ...PictureLora.groups,
          for (final m in menu.models)
            for (final other in m.loras)
              if (other.group.isNotEmpty && (!other.place.hidden || widget.client.showsHiddenLoras(widget.chat))) other.group,
        }),
      );

  /// [models] have it, if that is to be said: then there is nothing to choose.
  Widget _row(PictureLora l, PictureOptions now, PictureMenu menu, List<PictureModel>? models) {
    final title = l.place.hidden
        ? Row(spacing: 6, children: [
            Flexible(child: Text(l.short)),
            Icon(Icons.visibility_off_outlined, size: 16, semanticLabel: tr('Sensitive')),
          ])
        : Text(l.short);
    if (models != null) {
      return ListTile(
        dense: true,
        title: title,
        subtitle: Text([for (final m in models) m.label].join(', ')),
        trailing: menu.arranges ? const Icon(Icons.chevron_right) : null,
        onTap: menu.arranges ? () => _open(l, menu) : null,
      );
    }
    return CheckboxListTile(
        controlAffinity: ListTileControlAffinity.leading,
        dense: true,
        value: now.loras.containsKey(l.name),
        title: title,
        subtitle: l.words.isEmpty ? null : Text(l.words, maxLines: 1, overflow: TextOverflow.ellipsis),
        secondary: !menu.arranges
            ? null
            : IconButton(
                onPressed: () => _open(l, menu),
                tooltip: tr('Options for {0}', [l.label]),
                icon: const Icon(Icons.more_vert),
              ),
        onChanged: (on) => widget.client.setPictureOptions(widget.chat, widget.kind!, now.withLora(l.name, on! ? l.strength.clamp(0, 1.5) : null)),
      );
  }
}

String loraGroupWords(String group) => switch (group) { '' => tr('Other'), pinnedLoras => tr('Pinned'), 'Light' => tr('Lighting'), _ when PictureLora.groups.contains(group) => tr(group), _ => group };

/// Its name, its group, and whether it is on the list. For a new one also
/// where it is.
class LoraDialog extends StatefulWidget {
  const LoraDialog(this.lora, {super.key, required this.client, required this.chat, required this.groups});

  /// Null to add one.
  final PictureLora? lora;
  final ChatClient client;
  final String chat;

  /// Those there are, to choose from.
  final Set<String> groups;

  @override
  State<LoraDialog> createState() => _LoraDialogState();
}

class _LoraDialogState extends State<LoraDialog> {
  late final _title = TextEditingController(text: _place.title);
  late final _group = TextEditingController(text: switch (_place.group) { '' => '', final own => loraGroupWords(own) });
  late final _place = widget.lora?.place ?? const LoraPlace();
  late bool _pinned = _place.pinned, _hidden = _place.hidden;
  bool _busy = false;

  final _link = TextEditingController();

  /// What the bot was asked to add. Asked again without an answer, it is the
  /// same: the bot may have it already.
  (String id, String link)? _asked;
  Timer? _next;

  /// What the bot says while it adds it.
  String _going = '';
  String _error = '';

  @override
  void dispose() {
    _next?.cancel();
    _link.dispose();
    _title.dispose();
    _group.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final link = _link.text.trim(), l = widget.lora;
    if (l == null && !isLoraLink(link)) return setState(() => _error = tr('Paste the link to a LoRA on Civitai.'));
    setState(() {
      _busy = true;
      _error = '';
    });
    final said = _group.text.trim();
    final group = widget.groups.where((g) => loraGroupWords(g).toLowerCase() == said.toLowerCase()).firstOrNull ?? said;
    final title = _title.text.trim();
    if (l == null) {
      if (_asked?.$2 != link) _asked = ('${DateTime.now().microsecondsSinceEpoch}', link);
      final taken = await widget.client.addLora(widget.chat, _asked!.$1, link, LoraPlace(title: title, group: group, pinned: _pinned, hidden: _hidden));
      if (!mounted) return;
      if (taken) return _follow();
      return setState(() {
        _busy = false;
        _error = tr('Not added: the bot isn\'t answering.');
      });
    }
    final kept = await widget.client.placeLora(widget.chat, l.name,
        LoraPlace(title: title == l.ownLabel ? '' : title, group: group == l.ownGroup ? '' : group, pinned: _pinned, hidden: _hidden));
    if (!mounted) return;
    if (kept) return Navigator.pop(context);
    setState(() {
      _busy = false;
      _error = tr('Not saved: the bot isn\'t answering.');
    });
  }

  /// Until it is over. Without this dialog it goes on too.
  void _follow() {
    final now = widget.client.pictureMenu(widget.chat)?.adding.where((a) => a.id == _asked!.$1).firstOrNull;
    if (now != null && now.added && now.over) return Navigator.pop(context);
    setState(() {
      _going = now == null || now.over ? '' : now.text;
      if (now == null || now.over) {
        _busy = false;
        _asked = null;
        _error = now == null || now.text.isEmpty ? tr('Not added.') : now.text;
        return;
      }
      _next = Timer(const Duration(seconds: 3), () async {
        await widget.client.askPictureMenu(widget.chat);
        if (mounted) _follow();
      });
    });
  }

  Future<void> _delete(PictureLora l) async {
    final name = l.label;
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Delete {0}?', [name])),
        content: Text(tr('This deletes its files on the computer that makes the pictures, for all models. It can\'t be undone.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('Cancel'))),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(tr('Delete'), style: TextStyle(color: Theme.of(context).colorScheme.error))),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = '';
    });
    final gone = await widget.client.deleteLora(widget.chat, l.name);
    if (!mounted) return;
    if (gone) return Navigator.pop(context);
    setState(() {
      _busy = false;
      _error = tr('It may not be deleted: there was no answer.');
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.lora?.ownLabel ?? tr('Add a LoRA')),
        scrollable: true,
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            if (widget.lora == null)
              TextField(
                controller: _link,
                enabled: !_busy,
                autocorrect: false,
                keyboardType: TextInputType.url,
                decoration: InputDecoration(
                    labelText: tr('Link on Civitai'),
                    hintText: 'https://civitai.com/models/…',
                    helperText: tr('Added for every model it has a version for.'),
                    helperMaxLines: 3,
                    floatingLabelBehavior: FloatingLabelBehavior.always,
                    border: const OutlineInputBorder()),
              ),
            TextField(
              controller: _title,
              maxLength: 60,
              decoration: InputDecoration(
                  labelText: tr('Name'), hintText: widget.lora?.ownLabel ?? tr('As on Civitai'), floatingLabelBehavior: FloatingLabelBehavior.always, counterText: '', border: const OutlineInputBorder()),
            ),
            TextField(
              controller: _group,
              maxLength: 60,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                  labelText: tr('Group'), hintText: loraGroupWords(widget.lora?.ownGroup ?? ''), floatingLabelBehavior: FloatingLabelBehavior.always, counterText: '', border: const OutlineInputBorder()),
            ),
            Wrap(
              spacing: 8,
              children: [
                for (final g in widget.groups)
                  ChoiceChip(label: Text(loraGroupWords(g)), selected: _group.text.trim() == loraGroupWords(g), onSelected: (on) => setState(() => _group.text = on ? loraGroupWords(g) : '')),
              ],
            ),
            SwitchListTile(contentPadding: EdgeInsets.zero, value: _pinned, title: Text(tr('Pin to top')), onChanged: (on) => setState(() => _pinned = on)),
            // Else nothing says that there are any.
            if (widget.client.showsHiddenLoras(widget.chat))
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _hidden,
                title: Text(tr('Sensitive')),
                subtitle: Text(tr('Only on the list while you show sensitive LoRAs.')),
                onChanged: (on) => setState(() => _hidden = on),
              ),
            if (widget.lora case final l? when widget.client.pictureMenu(widget.chat)?.deletes ?? false)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: _busy ? null : () => _delete(l),
                  style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
                  icon: const Icon(Icons.delete_outline),
                  label: Text(tr('Delete…')),
                ),
              ),
            if (_busy && widget.lora == null) ...[
              LinearProgressIndicator(semanticsLabel: tr('Loading')),
              if (_going.isNotEmpty) Text('$_going\n${tr('You can close this, it goes on.')}'),
            ],
            if (_error.isNotEmpty)
              Semantics(
                liveRegion: true,
                child: Text(_error, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
          ],
        ),
        actions: [
          TextButton(onPressed: _busy && _going.isEmpty ? null : () => Navigator.pop(context), child: Text(_going.isEmpty ? tr('Cancel') : tr('Close'))),
          FilledButton(onPressed: _busy ? null : _save, child: Text(widget.lora == null ? tr('Add') : tr('Save'))),
        ],
      );
}

/// Above the message box: what goes with the next prompt. Each can be taken
/// away.
class ChosenOptions extends StatelessWidget {
  const ChosenOptions({super.key, required this.client, required this.chat});
  final ChatClient client;
  final String chat;

  @override
  Widget build(BuildContext context) {
    final kind = client.nextPicture(chat);
    final o = client.pictureOptions(chat, kind);
    final marked = client.marked(chat);
    final edits = client.editsPictures(chat);
    if (o.isEmpty && marked == null && !edits) return const SizedBox.shrink();
    final menu = client.pictureMenu(chat);
    String model(String name) => name == PictureOptions.all ? tr('All models') : menu?.modelWords(name) ?? name;
    Widget chip(String label, PictureOptions without) => InputChip(
          label: Text(label),
          visualDensity: VisualDensity.compact,
          onPressed: () => pickPictureOptions(context, client, chat),
          onDeleted: () => client.setPictureOptions(chat, kind, without),
          deleteButtonTooltipMessage: tr('Without {0}', [label]),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 0, 4),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          spacing: 6,
          children: [
            if (edits)
              InputChip(
                label: Text(tr('Editing pictures')),
                visualDensity: VisualDensity.compact,
                onPressed: () => pickPictureOptions(context, client, chat),
                onDeleted: () => client.setEditsPictures(chat, false),
                deleteButtonTooltipMessage: tr('Without {0}', [tr('Editing pictures')]),
              ),
            if (marked != null)
              InputChip(
                avatar: Image.memory(marked, fit: BoxFit.contain, excludeFromSemantics: true),
                label: Text(tr('Marked area')),
                visualDensity: VisualDensity.compact,
                onDeleted: client.isSending(chat) ? null : () => client.mark(chat, null),
                deleteButtonTooltipMessage: tr('Without {0}', [tr('Marked area')]),
              ),
            if (o.model case final name?)
              // Its LoRAs may not be the usual model's.
              chip(model(name), menu == null ? o.withModel(null) : o.withModel(null).fitting(menu, kind, hidden: client.showsHiddenLoras(chat))),
            for (final l in o.loras.entries) chip('${menu?.loraWords(l.key) ?? l.key} ${strengthWords(l.value)}', o.withLora(l.key, null)),
            if (o.size case (final w, final h) && final size)
              chip(_sizes.where((s) => s.$2 == size).firstOrNull?.$1 ?? '$w×$h', o.withSize(null)),
            if (o.steps case final steps?) chip(tr('{0} steps', [steps]), o.withSteps(null)),
            if (o.preview case final n?) chip('P${previewWords(n).substring(1)}', o.withPreview(null)),
            if (o.seed case final seed?) chip(tr('Seed {0}', [seed]), o.withSeed(null)),
          ],
        ),
      ),
    );
  }
}

/// Below a prompt that was sent.
class SentOptions extends StatelessWidget {
  const SentOptions(this.words, {super.key, required this.color});
  final List<String> words;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 2),
        child: Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            for (final w in words)
              DecoratedBox(
                decoration: BoxDecoration(border: Border.all(color: color.withValues(alpha: 0.4)), borderRadius: BorderRadius.circular(8)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  child: Text(w, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: color)),
                ),
              ),
          ],
        ),
      );
}
