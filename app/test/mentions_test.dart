import 'package:client/chat/mentions.dart';
import 'package:client/ui/marks.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final m = Mentions({
    'scott@a.org': 'Scott',
    'sue@a.org': 'Mum',
    'anna@a.org': 'Anna',
    'am@a.org': 'Anna Maria',
    'notes@a.org': 'notes',
    'jo@a.org': 'Jo',
    'jo@b.org': 'Jörg',
  }, 'scott@a.org');

  test('nobody else sees what one calls someone', () {
    expect(m.written('Hi @Mum, and @anna maria!'), 'Hi @sue, and @am!');
    expect(m.written('@Anna @Jörg @Jo'), '@anna @jo@b.org @jo@a.org');
    expect(m.written('@Mumble, me@mum.org, https://x.org/@Mum'), '@Mumble, me@mum.org, https://x.org/@Mum');
    // Of the same group on her device.
    final hers = Mentions({'scott@a.org': 'Scotty', 'sue@a.org': 'Sue'}, 'sue@a.org');
    expect(hers.shown(m.written('@Mum: ask @Scott.')), '@Sue: ask @Scotty.');
    expect(hers.namesMe('hi @SUE.'), isTrue);
    expect(hers.namesMe('hi @suet, a@sue'), isFalse);
  });

  test('shown, and back again to change it', () {
    expect(m.shown('@sue. @jo@b.org, @jo@a.org @jo @nobody'), '@Mum. @Jörg, @Jo @jo @nobody');
    for (final text in ['@sue and @am', '@jo@b.org?', 'plain', '@notes undo']) {
      expect(m.written(m.shown(text)), text);
    }
    expect(Mentions({'a@a.org': 'Sam', 'b@a.org': 'sam'}, 'a@a.org').written('@Sam'), '@Sam', reason: 'could be either');
  });

  test('names stand out in a message, but not in code or a link', () {
    List<String> bits(String text) => [for (final b in bitsOf(text, agent: false, names: m)) b.toString()];
    final all = bitsOf('Hi *@sue*, @scott! `@sue` https://x.org/@sue', agent: false, names: m);
    expect([for (final b in all) if (b.named) (b.text, b.bold, b.me)], [('@Mum', true, false), ('@Scott', false, true)]);
    expect([for (final b in all) b.text].join(), 'Hi @Mum, @Scott! @sue https://x.org/@sue');
    expect(shownText('@jo@b.org and @sue', agent: false, names: m), '@Jörg and @Mum');
    expect(bits('no names'), ['no names']);
  });

  test('whom one can mean', () {
    List<String> found(String s) => [for (final p in m.find(s)) p.name];
    expect(found(''), hasLength(6));
    expect(found('an'), ['Anna', 'Anna Maria']);
    expect(found('ma'), ['Anna Maria']);
    expect(found('su'), ['Mum']);
    expect(found('sco'), isEmpty, reason: 'not oneself');
    expect(mentionTyped('Hi @an', 6), (start: 3, letters: 'an'));
    expect(mentionTyped('@', 1), (start: 0, letters: ''));
    expect(mentionTyped('me@an', 5), isNull);
    expect(mentionTyped('@an na', 6), isNull);
  });
}
