import 'dart:convert';
import '../words/tr.dart';

/// What the picture bot can do, and what was chosen of it. The bot itself only
/// knows text: the choice goes at the end of a prompt, as "--model krea".

/// One is for pictures from nothing, or for changing some.
enum PictureKind {
  fresh('new'),
  edit('edit');

  const PictureKind(this.name);

  /// What the bot calls it.
  final String name;
}

/// How the user wants to see a LoRA. The bot keeps it, for all devices.
class LoraPlace {
  const LoraPlace({this.title = '', this.group = '', this.pinned = false, this.hidden = false});

  /// Empty for as it comes.
  final String title, group;
  final bool pinned, hidden;

  Map<String, Object> toJson() => {
        if (title.isNotEmpty) 'title': title,
        if (group.isNotEmpty) 'group': group,
        if (pinned) 'pinned': true,
        if (hidden) 'hidden': true,
      };
}

/// How it goes with one that is being added: [text] is what the bot says of it.
typedef LoraAdding = ({String id, String text, bool over, bool added});

/// A page of Civitai, or a file there, as the bot takes it (imagebot/bot.py).
bool isLoraLink(String text) => RegExp(
        r'^https?://(www\.)?civitai\.(com|red|green)/(models/\d{1,12}([/?#]\S*)?|api/download/models/\d{1,12}/?([?#]\S*)?)$',
        caseSensitive: false)
    .hasMatch(text);

class PictureLora {
  const PictureLora(this.name, {this.title = '', this.strength = 1, this.words = '', this.place = const LoraPlace()});
  final String name;
  final String title;

  /// The usual one.
  final double strength;

  /// What to write in the prompt for it to work.
  final String words;
  final LoraPlace place;

  /// 'Style pixel art' for style-pixel-art, else as it is.
  String get label => place.title.isEmpty ? ownLabel : place.title;

  /// Without the user's name for it.
  String get ownLabel => switch (_parts) { _ when title.isNotEmpty => title, (final group, final rest) => '$group $rest', _ => name };

  /// 'Style'; empty when its name begins with no known group.
  String get ownGroup => _parts?.$1 ?? '';
  String get group => place.group.isEmpty ? ownGroup : place.group;

  /// 'Pixel art', below the group's name.
  String get short => switch (_parts) {
        (_, final rest) when title.isEmpty && place.title.isEmpty => rest[0].toUpperCase() + rest.substring(1),
        _ => label,
      };

  /// How the bot's own collection names them (imagebot, mac/loras.txt).
  static const groups = ['Photo', 'Film', 'Light', 'Style', 'Detail', 'Edit'];
  (String, String)? get _parts {
    final at = name.indexOf('-');
    final group = at < 1 ? null : groups.where((g) => g.toLowerCase() == name.substring(0, at).toLowerCase()).firstOrNull;
    final rest = name.substring(at + 1).replaceAll('-', ' ').trim();
    return group == null || rest.isEmpty ? null : (group, rest);
  }

  /// Each word of [query] is somewhere in it.
  bool matches(String query) {
    String plain(String s) => s.toLowerCase().replaceAll(RegExp(r'[-_\s]+'), ' ');
    final all = plain('$name $title ${place.title} $words');
    return plain(query).trim().split(' ').every(all.contains);
  }
}

/// Instead of a group's name. No group can be called that.
const pinnedLoras = '\n';

/// By group: the pinned ones, the bot's groups in a fixed order, the user's own,
/// and last those without one. By name in each.
List<(String, List<PictureLora>)> inGroups(Iterable<PictureLora> loras) {
  final by = <String, List<PictureLora>>{};
  for (final l in loras) {
    (by[l.place.pinned ? pinnedLoras : l.group] ??= []).add(l);
  }
  return [
    for (final g in [
      pinnedLoras,
      ...PictureLora.groups,
      ...by.keys.where((g) => g.isNotEmpty && g != pinnedLoras && !PictureLora.groups.contains(g)).toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase())),
      '',
    ])
      if (by[g] case final some?) (g, some..sort((a, b) => a.short.toLowerCase().compareTo(b.short.toLowerCase()))),
  ];
}

class PictureModel {
  const PictureModel(this.name, {this.title = '', this.makes = const {}, this.usual = const {}, this.steps, this.size, this.masks = false, this.extends_ = false, this.loras = const []});
  final String name;
  final String title;
  final Set<PictureKind> makes;

  /// For what it is taken when none is chosen.
  final Set<PictureKind> usual;
  final int? steps;
  final (int, int)? size;

  /// It can change a marked area only.
  final bool masks;

  /// It can make a picture larger on some sides, with what could be there.
  final bool extends_;
  final List<PictureLora> loras;
  String get label => title.isEmpty ? name : title;
}

/// Where a picture can become larger, by the bot's names.
enum PictureSide {
  left('Left side'),
  top('Top'),
  right('Right side'),
  bottom('Bottom');

  const PictureSide(this._label);
  final String _label;
  String get label => tr(_label);
}

/// The ways to have a picture made once more, and what the bot calls them.
enum Repeat {
  again('again', 'Again'),
  seed('again same seed', 'Same seed'),
  settings('again same settings', 'Same settings');

  const Repeat(this.order, this._label);
  final String order, _label;
  String get label => tr(_label);
}

/// The models and LoRAs there are. The names can be private: not for logs.
class PictureMenu {
  const PictureMenu({this.worker = '', this.ready = false, this.previews = false, this.arranges = false, this.deletes = false, this.adds = false, this.upscales = false, this.adding = const [], this.models = const []});

  /// The computer that draws.
  final String worker;

  /// It is on. If not, this is what it had the last time.
  final bool ready;

  /// It can show a picture while it makes it.
  final bool previews;

  /// It keeps how the user arranges the LoRAs.
  final bool arranges;

  /// The computer can delete one, now.
  final bool deletes;

  /// The computer can add one of Civitai, now.
  final bool adds;

  /// It can make a picture larger.
  final bool upscales;

  /// Those it was asked to add from the app, also some that are done.
  final List<LoraAdding> adding;
  final List<PictureModel> models;

  /// Each LoRA once, and the models that have it.
  List<(PictureLora, List<PictureModel>)> get loras {
    final by = <String, (PictureLora, List<PictureModel>)>{};
    for (final m in models) {
      for (final l in m.loras) {
        (by[l.name] ??= (l, [])).$2.add(m);
      }
    }
    return by.values.toList();
  }

  /// What the user calls a LoRA, or else its name.
  String loraWords(String name) {
    for (final m in models) {
      for (final l in m.loras) {
        if (l.name == name && l.place.title.isNotEmpty) return l.place.title;
      }
    }
    return name;
  }

  String modelWords(String name) => models.where((m) => m.name == name).firstOrNull?.label ?? name;

  List<PictureModel> of(PictureKind kind) => [for (final m in models) if (m.makes.contains(kind)) m];

  /// Null when it can't be read. What is not known is left out.
  static PictureMenu? parse(String text) {
    final Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      return null;
    }
    if (json is! Map || json['models'] is! List) return null;
    return PictureMenu(
      worker: _text(json['worker']),
      ready: json['ready'] == true,
      previews: switch (json['can']) { final List can => can.contains('previews'), _ => false },
      arranges: switch (json['can']) { final List can => can.contains('arrange'), _ => false },
      deletes: json['ready'] == true && switch (json['can']) { final List can => can.contains('delete'), _ => false },
      adds: json['ready'] == true && switch (json['can']) { final List can => can.contains('add'), _ => false },
      upscales: switch (json['can']) { final List can => can.contains('upscale'), _ => false },
      adding: [
        if (json['adding'] case final List all)
          for (final a in all)
            if (a is Map && a['id'] is String) (id: a['id'] as String, text: _text(a['text']), over: a['over'] == true, added: a['added'] == true),
      ],
      models: [
        for (final m in json['models'] as List)
          if (m is Map && _name(m['name']))
            PictureModel(
              m['name'] as String,
              title: _text(m['title']),
              makes: _kinds(m['makes']),
              usual: _kinds(m['usual']),
              steps: m['steps'] is int ? m['steps'] as int : null,
              size: switch (m['size']) { [final int w, final int h] => (w, h), _ => null },
              masks: m['mask'] == true,
              extends_: m['extend'] == true,
              loras: [
                if (m['loras'] case final List loras)
                  for (final l in loras)
                    if (l is Map && _name(l['name']))
                      PictureLora(l['name'] as String,
                          title: _text(l['title']), words: _text(l['words']), strength: switch (l['strength']) { final num n when n.isFinite => n.toDouble(), _ => 1 }, place: _place(l['own'])),
              ],
            ),
      ],
    );
  }

  static String _text(Object? value) => value is String ? value.trim() : '';

  static LoraPlace _place(Object? own) => own is! Map
      ? const LoraPlace()
      : LoraPlace(title: _text(own['title']), group: _text(own['group']), pinned: own['pinned'] == true, hidden: own['hidden'] == true);

  /// One that can be written behind an option.
  static bool _name(Object? value) => value is String && RegExp(r'^[^\s,;:]+$').hasMatch(value);
  static Set<PictureKind> _kinds(Object? value) =>
      {if (value is List) for (final k in PictureKind.values) if (value.contains(k.name)) k};
}

/// What was chosen for the next pictures of one kind.
class PictureOptions {
  const PictureOptions({this.model, this.loras = const {}, this.steps, this.size, this.seed, this.preview});

  /// Null for the usual one, [all] for each of them.
  final String? model;
  static const all = 'all';

  /// How strong each is.
  final Map<String, double> loras;
  final int? steps;
  final (int, int)? size;
  final int? seed;

  /// After how many steps each it shows what it has. Null for not at all.
  final int? preview;

  bool get isEmpty => model == null && loras.isEmpty && steps == null && size == null && seed == null && preview == null;

  PictureOptions withModel(String? model) => PictureOptions(model: model, loras: loras, steps: steps, size: size, seed: seed, preview: preview);
  PictureOptions withSteps(int? steps) => PictureOptions(model: model, loras: loras, steps: steps, size: size, seed: seed, preview: preview);
  PictureOptions withSize((int, int)? size) => PictureOptions(model: model, loras: loras, steps: steps, size: size, seed: seed, preview: preview);
  PictureOptions withSeed(int? seed) => PictureOptions(model: model, loras: loras, steps: steps, size: size, seed: seed, preview: preview);
  PictureOptions withPreview(int? preview) => PictureOptions(model: model, loras: loras, steps: steps, size: size, seed: seed, preview: preview);
  PictureOptions withLora(String name, double? strength) => PictureOptions(
      model: model, loras: {...loras, name: ?strength}..removeWhere((n, _) => n == name && strength == null), steps: steps, size: size, seed: seed, preview: preview);

  /// The LoRAs to choose from: those of the model, or with all of them those
  /// that any has. The hidden ones only with [hidden].
  List<PictureLora> lorasIn(PictureMenu menu, PictureKind kind, {bool hidden = false}) {
    final models = menu.of(kind);
    final chosen = switch (model) {
      all => models,
      null => [?(models.where((m) => m.usual.contains(kind)).firstOrNull ?? models.firstOrNull)],
      final name => models.where((m) => m.name == name),
    };
    return {for (final m in chosen) for (final l in m.loras) if (hidden || !l.place.hidden) l.name: l}.values.toList();
  }

  /// Without what is not there (any more).
  PictureOptions fitting(PictureMenu menu, PictureKind kind, {bool hidden = false}) {
    final there = model == all || menu.of(kind).any((m) => m.name == model);
    final now = there ? this : withModel(null);
    final names = {for (final l in now.lorasIn(menu, kind, hidden: hidden)) l.name};
    return PictureOptions(
        model: now.model, loras: {for (final l in loras.entries) if (names.contains(l.key)) l.key: l.value}, steps: steps, size: size, seed: seed, preview: preview);
  }

  /// [prompt] with these at its end. What is written there already counts, and
  /// so do words that are no prompt.
  String addTo(String prompt) {
    final text = prompt.trimRight();
    final said = PicturePrompt.parse(text);
    if (isEmpty || said.prompt.isEmpty || isOrder(text) || keepsSettings(text)) return prompt;
    bool open(String name) => !said.names.contains(name);
    return [
      text,
      if (model != null && open('model')) '--model $model',
      if (loras.isNotEmpty && open('lora')) '--lora ${[for (final l in loras.entries) '${l.key}:${strengthWords(l.value)}'].join(', ')}',
      if (steps != null && open('steps')) '--steps $steps',
      if (size case (final w, final h) when open('size')) '--size ${w}x$h',
      if (seed != null && open('seed') && takesSeed(text)) '--seed $seed',
      if (preview != null && open('preview')) '--preview $preview',
    ].join(' ');
  }

  // As the bot reads them (imagebot/bot.py).
  static final _orders = RegExp(r'^((cancel|stop|loras|update|(upscale|enlarge)( [1-9]x?)?)[.! ]*|(add\b(\s+loras?\b)?:?\s*)?(https?://(www\.)?civitai\.(com|red|green)/\S*\s*)+)$', caseSensitive: false);
  static final _again = RegExp(r'^(?:again|(?:again,? (?:with )?)?(?:the )?same (seed|settings)(?: again)?)[.! ]*$', caseSensitive: false);

  /// Something to tell the bot, and no picture to make.
  static bool isOrder(String text) => _orders.hasMatch(PicturePrompt.parse(text).prompt);

  /// The same prompt once more, with the options behind it.
  static bool isAgain(String text) => _again.hasMatch(PicturePrompt.parse(text).prompt);

  /// Not "again same seed": one of its own would win.
  static bool takesSeed(String text) => _same(text) == null;

  /// "again same settings": the bot has them, and these would change them.
  static bool keepsSettings(String text) => _same(text) == 'settings';

  static String? _same(String text) => _again.firstMatch(PicturePrompt.parse(text).prompt)?[1]?.toLowerCase();

  Map<String, Object> toJson() => {
        'model': ?model,
        if (loras.isNotEmpty) 'loras': loras,
        'steps': ?steps,
        if (size case (final w, final h)) 'size': [w, h],
        'seed': ?seed,
        'preview': ?preview,
      };

  static PictureOptions fromJson(Object? json) => json is! Map
      ? const PictureOptions()
      : PictureOptions(
          model: json['model'] as String?,
          loras: {if (json['loras'] case final Map loras) for (final l in loras.entries) '${l.key}': (l.value as num).toDouble()},
          steps: json['steps'] as int?,
          size: switch (json['size']) { [final int w, final int h] => (w, h), _ => null },
          seed: json['seed'] as int?,
          preview: json['preview'] as int?,
        );
}

/// 'preview every 2 steps'.
String previewWords(int? steps) => steps == 0 ? tr('no preview') : steps == null || steps == 1 ? tr('preview every step') : tr('preview every {0} steps', [steps]);

/// '0.8', '1'.
String strengthWords(double strength) =>
    strength.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

/// A prompt as it was sent, apart from the options at its end.
class PicturePrompt {
  const PicturePrompt(this.prompt, this.options);
  final String prompt;

  /// Name and value, as written.
  final List<(String, String)> options;
  Set<String> get names => {for (final (name, _) in options) name};

  /// To show one by one: 'krea', 'film 0.8', '12 steps'. By the user's own names
  /// for them, where [menu] has some.
  List<String> words([PictureMenu? menu]) => [
        for (final (name, value) in options)
          ...switch (name) {
            'lora' => [for (final l in value.split(RegExp(r'\s*[,;]\s*'))) if (l.isNotEmpty) _lora(l, menu)],
            'mask' => [], // is shown as a picture
            'extend' => [for (final s in value.split(RegExp(r'\s*[,;]\s*'))) if (s.isNotEmpty) _side(s)],
            'steps' => [tr('{0} steps', [value])],
            'seed' => [tr('seed {0}', [value])],
            'preview' => [previewWords(int.tryParse(value))],
            'model' when value.toLowerCase() == PictureOptions.all => [tr('all models')],
            'model' => [menu?.modelWords(value) ?? value],
            _ => [value],
          },
      ];

  static String _side(String written) {
    final [name, ...percent] = written.split(':');
    return [PictureSide.values.asNameMap()[name]?.label ?? name, for (final p in percent) '+$p %'].join(' ');
  }

  /// The address of the picture that says what is to change.
  String? get mask => options.where((o) => o.$1 == 'mask').firstOrNull?.$2;

  /// [text] without that address, which says nothing and is long.
  static String withoutMask(String text) => text.replaceAll(RegExp(r'\s*--mask aesgcm://\S+'), '');

  static String _lora(String written, PictureMenu? menu) {
    final [name, ...strength] = written.split(':');
    return [menu?.loraWords(name) ?? name, ...strength].join(' ');
  }

  // As the bot reads them (imagebot/options.py). Phones turn "--" into a dash.
  static final _last =
      RegExp(r'(?:^|\s)(?:--|[—–])\s?(model|lora|steps|size|seed|preview|mask|extend)[ =]+([^\s,;]+(?:\s*[,;]\s*(?![-—–])[^\s,;]+)*)[,;]?\s*$', caseSensitive: false);

  static PicturePrompt parse(String text) {
    final options = <(String, String)>[];
    var rest = text;
    for (var match = _last.firstMatch(rest); match != null; match = _last.firstMatch(rest)) {
      options.insert(0, (match[1]!.toLowerCase(), match[2]!));
      rest = rest.substring(0, match.start);
    }
    return PicturePrompt(rest.trim(), options);
  }
}
