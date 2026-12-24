import 'package:client/emoji/emoji.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  String all(String s, {List<String> recent = const []}) =>
      findEmojis(s, recent: recent, limit: 4).map((e) => e.names.first).join(' ');

  test('finds by name first, then by meaning', () {
    expect(allEmojis, hasLength(1870));
    expect(findEmojis('smile').first.text, '😄');
    expect(findEmojis('+1').first.text, '👍');
    expect(all('smi').split(' ').take(2), ['smiley', 'smile']);
    expect(all('SMI', recent: ['😄']), startsWith('smile '));
    expect(findEmojis('happy'), isNotEmpty);
    expect(findEmojis('red heart').first.text, '❤️');
    expect(findEmojis('thu').first.nameFor('thu'), 'thumbsup');
    expect(findEmojis('thu').map((e) => e.names.first), isNot(contains('lithuania')));
    expect(findEmojis('zzzz'), isEmpty);
    expect(findEmojis(' : '), isEmpty);
  });

  test('knows what is being typed', () {
    String? typed(String s) => emojiTyped(s, s.length)?.letters;
    expect(typed(':smi'), 'smi');
    expect(typed('Hi :smi'), 'smi');
    expect(typed('(:+1'), '+1');
    expect(typed('Hi\n:ta'), 'ta');
    for (final s in [':s', '10:30', 'https://x', 'a:bc', ': no', ':smi ', '::ab']) {
      expect(typed(s), isNull, reason: s);
    }
    expect(emojiTyped('Hi :smile you', 7)!.letters, 'smi');
    expect(emojiTyped('Hi :smile', 7)!.start, 3);
    expect(emojiFinished('Hi :tada:', 9)!.emoji.text, '🎉');
    expect(emojiFinished('Hi :nope_:', 10), isNull);
    expect(emojiFinished('at 10:30:', 9), isNull);
  });

  test('smileys become emojis, at once or when nothing else can follow', () {
    String? now(String s, {bool last = false}) => smileyTyped(s, s.length, last: last)?.emoji;
    expect(now(':)'), '🙂');
    expect(now('Hi :D'), '😄');
    expect(now('Hi\n;-)'), '😉');
    expect(now("Oh :'("), '😢');
    expect(now('Great:)'), '🙂');
    expect(smileyTyped('Great:)', 7)!.start, 5);
    for (final s in [':p', '<3', ':/', ':o', 'xD']) {
      expect(now(s), isNull, reason: s); // :party: and <30
      expect(now('$s '), isNotNull, reason: s);
      expect(now(s, last: true), isNotNull, reason: s);
      expect(now('$s  '), isNull, reason: s);
    }
    for (final s in ['', ' ', 'http:/', 'https://', 'C:D', 'f(x);)', ':pa', '<30 ', '`:)', 'maxD ', ':) ', '10:30 ', '::)']) {
      expect(now(s), isNull, reason: s);
      expect(now(s, last: true), isNull, reason: s);
    }
    expect(smileyTyped('Hi :) you', 5)!.start, 3);
  });
}
