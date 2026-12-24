import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../chat/client.dart';
import '../chat/picture_menu.dart';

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

const _sizes = [('Square', (1024, 1024)), ('Portrait', (832, 1216)), ('Landscape', (1216, 832))];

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
                  child: Text(_kind == PictureKind.fresh ? 'For new pictures' : 'To change a picture', style: theme.textTheme.titleLarge),
                ),
                TextButton(
                  onPressed: now.isEmpty
                      ? null
                      : () {
                          _steps.clear();
                          _seed.clear();
                          _set(const PictureOptions());
                        },
                  child: const Text('Reset'),
                ),
              ],
            ),
            if (_asking)
              const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: LinearProgressIndicator(semanticsLabel: 'Loading'))
            else if (_silent)
              Row(
                children: [
                  Expanded(child: Text(menu == null ? 'The bot doesn\'t answer.' : 'The bot doesn\'t answer. This is its last list.')),
                  TextButton(onPressed: () => setState(() => unawaited(_ask())), child: const Text('Try again')),
                ],
              )
            else if (menu != null && !menu.ready)
              Text('The ${menu.worker.isEmpty ? 'computer that draws' : menu.worker} is off.${menu.models.isEmpty ? '' : ' This is its last list.'}'),
            if (models.isNotEmpty) ...[
              title('Model'),
              choices([
                ('Usual (${usual!.label})', now.model == null, () => _model(menu!, null)),
                for (final m in models) (m.label, now.model == m.name, () => _model(menu!, m.name)),
                if (models.length > 1) ('Compare all', now.model == PictureOptions.all, () => _model(menu!, PictureOptions.all)),
              ]),
            ],
            if (loras.isNotEmpty) ...[
              title('LoRAs'),
              for (final l in loras) _lora(l, now.loras[l.name]),
            ],
            title('Size'),
            choices([
              ('Usual', now.size == null, () => _set(_now.withSize(null))),
              for (final (name, size) in _sizes) (name, now.size == size, () => _set(_now.withSize(size))),
            ]),
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [
                Expanded(
                  child: _number(_steps, 'Steps', model?.steps == null ? 'Usual' : 'Usual: ${model!.steps}', 3,
                      (n) => _set(_now.withSteps(n == null || n < 1 ? null : min(n, 200)))),
                ),
                Expanded(
                  child: _number(_seed, 'Seed, for the next one', 'Random', 10, (n) => _set(_now.withSeed(n == null ? null : min(n, 0xFFFFFFFF)))),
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
            secondary: strength == null ? null : Text(strengthWords(strength)),
            onChanged: (on) => _set(_now.withLora(l.name, on! ? l.strength.clamp(0, 1.5) : null)),
          ),
          if (strength != null)
            Slider(
              value: strength.clamp(0, 1.5),
              max: 1.5,
              divisions: 30,
              label: strengthWords(strength),
              semanticFormatterCallback: (v) => '${l.label}, strength ${strengthWords(v)}',
              onChanged: (v) => _set(_now.withLora(l.name, (v * 20).round() / 20)),
            ),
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
    if (o.isEmpty) return const SizedBox.shrink();
    final menu = client.pictureMenu(chat);
    String model(String name) =>
        name == PictureOptions.all ? 'All models' : menu?.models.where((m) => m.name == name).firstOrNull?.label ?? name;
    Widget chip(String label, PictureOptions without) => InputChip(
          label: Text(label),
          visualDensity: VisualDensity.compact,
          onPressed: () => pickPictureOptions(context, client, chat),
          onDeleted: () => client.setPictureOptions(chat, kind, without),
          deleteButtonTooltipMessage: 'Without $label',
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
            if (o.steps case final steps?) chip('$steps steps', o.withSteps(null)),
            if (o.seed case final seed?) chip('Seed $seed', o.withSeed(null)),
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
