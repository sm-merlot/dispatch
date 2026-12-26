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
  late final PictureKind _kind = widget.client.nextPicture(widget.chat);
  late final _steps = TextEditingController(text: '${_now.steps ?? ''}');
  late final _seed = TextEditingController(text: '${_now.seed ?? ''}');
  bool _asking = false, _silent = false;

  PictureOptions get _now => widget.client.pictureOptions(widget.chat, _kind);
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
  void _model(PictureMenu menu, String? name) => _set(_now.withModel(name).fitting(menu, _kind));

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: widget.client, builder: (context, _) => _sheet(context));

  Widget _sheet(BuildContext context) {
    final menu = widget.client.pictureMenu(widget.chat);
    final now = _now;
    final theme = Theme.of(context);
    final models = menu?.of(_kind) ?? const [];
    final usual = models.where((m) => m.usual.contains(_kind)).firstOrNull ?? models.firstOrNull;
    final model = now.model == null ? usual : models.where((m) => m.name == now.model).firstOrNull;
    final loras = menu == null ? const <PictureLora>[] : now.lorasIn(menu, _kind);
    final few = loras.length <= 8; // all of them fit here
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
                  child: Text(_kind == PictureKind.fresh ? tr('For new pictures') : tr('To change a picture'), style: theme.textTheme.titleLarge),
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
                  Expanded(child: Text(menu == null ? tr('The bot doesn\'t answer.') : tr('The bot doesn\'t answer. This is its last list.'))),
                  TextButton(onPressed: () => setState(() => unawaited(_ask())), child: Text(tr('Try again'))),
                ],
              )
            else if (menu != null && !menu.ready)
              Text('${menu.worker.isEmpty ? tr('The computer that draws is off.') : tr('The {0} is off.', [menu.worker])}${menu.models.isEmpty ? '' : ' ${tr('This is its last list.')}'}'),
            if (models.isNotEmpty) ...[
              title(tr('Model')),
              choices([
                (tr('Usual ({0})', [usual!.label]), now.model == null, () => _model(menu!, null)),
                for (final m in models) (m.label, now.model == m.name, () => _model(menu!, m.name)),
                if (models.length > 1) (tr('Compare all'), now.model == PictureOptions.all, () => _model(menu!, PictureOptions.all)),
              ]),
            ],
            if (loras.isNotEmpty) ...[
              title(tr('LoRAs')),
              for (final l in loras)
                if (few || now.loras.containsKey(l.name)) _lora(l, now.loras[l.name]),
              if (!few)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: OutlinedButton.icon(
                    onPressed: () => showModalBottomSheet<void>(
                      context: context,
                      showDragHandle: true,
                      isScrollControlled: true,
                      useSafeArea: true,
                      constraints: const BoxConstraints(maxWidth: 640),
                      builder: (_) => LoraSheet(client: widget.client, chat: widget.chat, kind: _kind),
                    ),
                    icon: const Icon(Icons.add),
                    label: Text(tr('Add LoRAs ({0})', [loras.length])),
                  ),
                ),
            ],
            title(tr('Size')),
            choices([
              (tr('Usual'), now.size == null, () => _set(_now.withSize(null))),
              for (final (name, size) in _sizes) (name, now.size == size, () => _set(_now.withSize(size))),
            ]),
            if (menu != null && menu.previews) ...[
              title(tr('Show it while it is made')),
              choices([
                (tr('Off'), now.preview == null, () => _set(_now.withPreview(null))),
                for (final n in _previews)
                  (n == 1 ? tr('Every step') : tr('Every {0} steps', [n]), now.preview == n, () => _set(_now.withPreview(n))),
              ]),
              Padding(padding: const EdgeInsets.only(top: 4), child: Text(tr('This takes longer, the more so the more often.'), style: theme.textTheme.bodySmall)),
            ],
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [
                Expanded(
                  child: _number(_steps, tr('Steps'), model?.steps == null ? tr('Usual') : tr('Usual: {0}', [model!.steps]), 3,
                      (n) => _set(_now.withSteps(n == null || n < 1 ? null : min(n, 200)))),
                ),
                Expanded(
                  child: _number(_seed, tr('Seed, for the next one'), tr('Random'), 10, (n) => _set(_now.withSeed(n == null ? null : min(n, 0xFFFFFFFF)))),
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
            subtitle: strength == null || l.words.isEmpty ? null : Text(tr('Write: {0}', [l.words])),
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

/// All LoRAs of the model, to search and choose from.
class LoraSheet extends StatefulWidget {
  const LoraSheet({super.key, required this.client, required this.chat, required this.kind});
  final ChatClient client;
  final String chat;
  final PictureKind kind;

  @override
  State<LoraSheet> createState() => _LoraSheetState();
}

class _LoraSheetState extends State<LoraSheet> {
  final _search = TextEditingController();

  /// Null for all groups.
  String? _group;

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
          final now = widget.client.pictureOptions(widget.chat, widget.kind);
          final all = inGroups(menu == null ? const [] : now.lorasIn(menu, widget.kind));
          final group = all.any((g) => g.$1 == _group) ? _group : null;
          final found = [
            for (final (name, loras) in all)
              if (group == null || group == name)
                if (loras.where((l) => l.matches(_search.text)).toList() case final some when some.isNotEmpty) (name, some),
          ];
          String title(String group) => group.isEmpty ? tr('Other') : tr(group == 'Light' ? 'Lighting' : group);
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
                        child: Text(now.loras.isEmpty ? tr('LoRAs') : tr('LoRAs, {0} chosen', [now.loras.length]), style: theme.textTheme.titleLarge),
                      ),
                      TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Done'))),
                    ],
                  ),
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
                if (all.length > 1)
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Row(
                      spacing: 8,
                      children: [
                        ChoiceChip(label: Text(tr('All')), selected: group == null, onSelected: (_) => setState(() => _group = null)),
                        for (final (name, _) in all)
                          ChoiceChip(label: Text(title(name)), selected: group == name, onSelected: (_) => setState(() => _group = name)),
                      ],
                    ),
                  ),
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
                                      child: Text(title(name), style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary)),
                                    ),
                                  ),
                                ),
                              SliverList.builder(itemCount: loras.length, itemBuilder: (_, i) => _row(loras[i], now)),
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

  Widget _row(PictureLora l, PictureOptions now) => CheckboxListTile(
        controlAffinity: ListTileControlAffinity.leading,
        dense: true,
        value: now.loras.containsKey(l.name),
        title: Text(l.short),
        subtitle: l.words.isEmpty ? null : Text(l.words, maxLines: 1, overflow: TextOverflow.ellipsis),
        onChanged: (on) => widget.client.setPictureOptions(widget.chat, widget.kind, now.withLora(l.name, on! ? l.strength.clamp(0, 1.5) : null)),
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
    if (o.isEmpty) return const SizedBox.shrink();
    final menu = client.pictureMenu(chat);
    String model(String name) =>
        name == PictureOptions.all ? tr('All models') : menu?.models.where((m) => m.name == name).firstOrNull?.label ?? name;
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
            if (o.model case final name?)
              // Its LoRAs may not be the usual model's.
              chip(model(name), menu == null ? o.withModel(null) : o.withModel(null).fitting(menu, kind)),
            for (final l in o.loras.entries) chip('${l.key} ${strengthWords(l.value)}', o.withLora(l.key, null)),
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
