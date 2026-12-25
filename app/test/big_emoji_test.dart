import 'package:client/emoji/big.dart';
import 'package:client/emoji/data.dart';
import 'package:client/emoji/emoji.dart';
import 'package:client/ui/celebration.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('every emoji of the picker can be big, in every size', () {
    expect(emojiCategories, isNotEmpty);
    for (final e in allEmojis) {
      for (var size = 0; size <= BigEmoji.most; size++) {
        final back = BigEmoji.parse(BigEmoji(e.text, size).message);
        expect((back?.text, back?.size), (e.text, size), reason: e.description);
      }
    }
  });

  test('up to three, and nothing else with them', () {
    expect(BigEmoji.parse('😀🎉❤️')?.text, '😀🎉❤️');
    expect(BigEmoji.parse('👍🏽')?.text, '👍🏽');
    for (final no in ['', '😀🎉❤️👍', 'Hi 😀', '😀!', '12', '1', '#', '©', '\u{2063}', '😀${'\u{2063}' * 6}', '😀🎉\u{2063}']) {
      expect(BigEmoji.parse(no), isNull, reason: no);
    }
  });

  test('what falls for a message', () {
    expect(celebrates('We got the house 🎉'), confetti);
    expect(celebrates('Love you ❤️'), '❤️');
    expect(celebrates('💙💛'), '💙');
    expect(celebrates('Fine 👍'), isNull);
  });
}
