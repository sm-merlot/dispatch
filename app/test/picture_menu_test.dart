import 'package:client/chat/picture_menu.dart';
import 'package:flutter_test/flutter_test.dart';

const menuJson = '{"v":1,"worker":"M4","ready":true,"later":1,"models":['
    '{"name":"krea","title":"Krea 2 Turbo","makes":["new"],"usual":["new"],"steps":8,"size":[1024,1024],"loras":[{"name":"film","strength":0.8},{"name":"grain"}]},'
    '{"name":"zimage","makes":["new"],"usual":[],"loras":[{"name":"ink","title":"Ink"}]},'
    '{"name":"qwen","makes":["edit","video"],"usual":["edit"],"steps":40,"loras":[]},'
    '{"name":"has space","makes":["new"]}, 7]}';

void main() {
  const fresh = PictureKind.fresh;
  final menu = PictureMenu.parse(menuJson)!;

  test('reads the menu, and leaves out what it does not know', () {
    expect((menu.worker, menu.ready), ('M4', true));
    expect([for (final m in menu.models) m.label], ['Krea 2 Turbo', 'zimage', 'qwen']);
    expect(menu.of(PictureKind.edit).single.steps, 40);
    expect(menu.models.first.size, (1024, 1024));
    expect([for (final l in menu.models.first.loras) (l.label, l.strength)], [('film', 0.8), ('grain', 1.0)]);
    for (final bad in ['', 'x', '[]', '{}', '{"models":{}}']) {
      expect(PictureMenu.parse(bad), isNull, reason: bad);
    }
    expect(PictureMenu.parse('{"ready":false,"models":[]}')!.ready, isFalse);
    expect(menu.previews, isFalse);
    expect(PictureMenu.parse('{"can":["previews","more"],"models":[]}')!.previews, isTrue);
    expect(PictureMenu.parse('{"can":"previews","models":[]}')!.previews, isFalse);
  });

  test('a choice goes to the end of the prompt', () {
    const all = PictureOptions(model: 'krea', loras: {'film': 0.8, 'grain': 1}, steps: 12, size: (1024, 768), seed: 7, preview: 2);
    const end = '--model krea --lora film:0.8, grain:1 --steps 12 --size 1024x768 --seed 7 --preview 2';
    expect(all.addTo('a café '), 'a café $end');
    expect(const PictureOptions().addTo('a café'), 'a café');
    // What is written counts.
    expect(const PictureOptions(model: 'krea', steps: 12).addTo('a café --steps 4'), 'a café --steps 4 --model krea');
    for (final order in ['loras', 'cancel', 'Update.', '', '--steps 3', 'https://civitai.com/models/12?modelVersionId=3',
        'add https://civitai.com/models/12/x', 'Add LoRAs: https://www.civitai.red/models/1 https://civitai.com/models/2']) {
      expect(all.addTo(order), order);
    }
    expect(all.addTo('add a hat'), 'add a hat $end');
    expect(all.addTo('again and again'), startsWith('again and again --model'));
    // The bot does it with these, and not with the earlier ones.
    expect(all.addTo('Again.'), 'Again. $end');
    expect(all.addTo('again --steps 3'), 'again --steps 3 --model krea --lora film:0.8, grain:1 --size 1024x768 --seed 7 --preview 2');
    expect(const PictureOptions().addTo('again'), 'again');
    for (final same in ['again same seed', 'Again, with the same seed.', 'same seed', 'The same seed again!']) {
      expect(all.addTo(same), '$same ${end.replaceFirst('--seed 7 ', '')}');
      expect(PictureOptions.isAgain(same), isTrue);
    }
    // The bot has these, and one's own options change them.
    for (final same in ['again same settings', 'Again, with the same settings!', 'same settings.', 'SAME settings again', 'same settings --steps 9']) {
      expect(all.addTo(same), same);
      expect((PictureOptions.isAgain(same), PictureOptions.takesSeed(same)), (true, false));
    }
    for (final prompt in ['same seed, but a car', 'again the same seedling', 'same settings as a cafe']) {
      expect(all.addTo(prompt), '$prompt $end');
      expect(PictureOptions.isAgain(prompt), isFalse);
    }
    expect(PictureOptions.fromJson(all.toJson()).addTo('x'), 'x $end');
  });

  test('a sent prompt is told from its options', () {
    final p = PicturePrompt.parse('a cat – orange --model krea —lora film:0.8, grain --steps 12 --size 64x64 --seed 7');
    expect(p.prompt, 'a cat – orange');
    expect(p.words(), ['krea', 'film 0.8', 'grain', '12 steps', '64x64', 'seed 7']);
    final menu = PictureMenu(models: const [
      PictureModel('krea', title: 'Krea 2', loras: [
        PictureLora('film', title: 'Film look', place: LoraPlace(title: 'Old cinema')),
        PictureLora('grain', title: 'Film grain'),
      ]),
    ]);
    expect(p.words(menu), ['Krea 2', 'Old cinema 0.8', 'grain', '12 steps', '64x64', 'seed 7']);
    expect(PicturePrompt.parse('--model is a word').options, isEmpty);
    expect(PicturePrompt.parse('x --model all').words(), ['all models']);
    expect(PicturePrompt.parse('x --preview 5 --seed 1').words(), ['preview every 5 steps', 'seed 1']);
    expect(PicturePrompt.parse('x --preview 1').words(), ['preview every step']);
    expect(PicturePrompt.parse('x --preview 0').words(), ['no preview']);
  });

  test('another model takes its own LoRAs only', () {
    const film = PictureOptions(loras: {'film': 0.8});
    expect(film.fitting(menu, fresh).loras, {'film': 0.8});
    expect(film.withPreview(2).withSeed(1).withSteps(3).fitting(menu, fresh).preview, 2);
    expect(film.withModel('zimage').fitting(menu, fresh).loras, isEmpty);
    expect(film.withModel('gone').fitting(menu, fresh).model, isNull);
    expect([for (final l in film.withModel('all').lorasIn(menu, fresh)) l.name], ['film', 'grain', 'ink']);
    expect(film.withLora('film', null).isEmpty, isTrue);
    expect(film.withLora('grain', 1).loras, {'film': 0.8, 'grain': 1.0});
  });

  test('LoRAs are where the user put them', () {
    final own = PictureMenu.parse('{"ready":true,"can":["arrange"],"models":[{"name":"krea","makes":["new"],"usual":["new"],"loras":['
        '{"name":"style-ink","own":{"title":"Old ink"}},{"name":"style-clay","own":{"group":"Mine"}},{"name":"photo-a","own":{"pinned":true}},'
        '{"name":"film-b","own":{"hidden":true,"title":"Reel"}},{"name":"zeta","own":3},{"name":"art-x","own":{"group":"cats"}}]}]}')!;
    List<(String, String)> list({bool hidden = false}) =>
        [for (final (group, loras) in inGroups(const PictureOptions().lorasIn(own, fresh, hidden: hidden))) for (final l in loras) (group, l.short)];
    expect(own.arranges, isTrue);
    expect(menu.arranges, isFalse);
    // Only while the computer is on.
    PictureMenu can(bool ready) => PictureMenu.parse('{"ready":$ready,"can":["add"],"adding":[{"id":"x","text":" Done ","over":true,"added":true},{"text":"y"}],"models":[]}')!;
    expect((can(true).adds, can(false).adds, menu.adds), (true, false, false));
    expect([for (final t in ['upscale', 'Upscale 3x', 'upscale the tower']) PictureOptions.isOrder(t)], [true, true, false]);
    expect(can(true).adding, [(id: 'x', text: 'Done', over: true, added: true)]);
    for (final (link, right) in [
      ('https://civitai.com/models/12', true),
      ('https://www.civitai.red/models/12/a-name?modelVersionId=3', true),
      ('https://civitai.com/api/download/models/3?type=Model', true),
      ('https://civitai.com/user/x', false),
      ('https://civitai.com.example.org/models/12', false),
      ('https://civitai.com/models/12 and more', false),
    ]) {
      expect(isLoraLink(link), right, reason: link);
    }
    expect(list(), [(pinnedLoras, 'A'), ('Style', 'Old ink'), ('cats', 'art-x'), ('Mine', 'Clay'), ('', 'zeta')]);
    expect(list(hidden: true), [(pinnedLoras, 'A'), ('Film', 'Reel'), ('Style', 'Old ink'), ('cats', 'art-x'), ('Mine', 'Clay'), ('', 'zeta')]);
    expect(own.models.single.loras.first.matches('old'), isTrue);
    // A hidden one is not chosen (any more).
    expect(const PictureOptions(loras: {'film-b': 1, 'zeta': 1}).fitting(own, fresh).loras, {'zeta': 1.0});
    expect(const PictureOptions(loras: {'film-b': 1}).fitting(own, fresh, hidden: true).loras, {'film-b': 1.0});
    expect(const LoraPlace(title: 'x', hidden: true).toJson(), {'title': 'x', 'hidden': true});
  });

  test('LoRAs come in groups by their names, and are found by any word', () {
    final all = [for (final n in ['zeta', 'style-pixel-art', 'Alpha_2', 'photo-phone', 'z-image-x', 'style-anime', 'style-']) PictureLora(n)];
    expect([for (final (g, some) in inGroups(all)) (g, [for (final l in some) l.short].join(','))],
        [('Photo', 'Phone'), ('Style', 'Anime,Pixel art'), ('', 'Alpha_2,style-,z-image-x,zeta')]);
    expect(all[1].label, 'Style pixel art');
    expect(const PictureLora('style-x', title: 'My own').short, 'My own');
    bool found(String q) => const PictureLora('style-pixel_art', words: '8 bit').matches(q);
    expect([found(''), found(' pixel '), found('ART style'), found('pixel-art'), found('bit'), found('film')], [true, true, true, true, true, false]);
  });

  test('how strong, in words', () {
    expect([for (final s in [0.0, 1.0, 0.8, 0.85, 1.5, -0.5]) strengthWords(s)], ['0', '1', '0.8', '0.85', '1.5', '-0.5']);
  });
}
