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
}
