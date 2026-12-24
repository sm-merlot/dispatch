import 'package:client/chat/poll.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a poll is a message and back', () {
    final poll = Poll(' When\nshall we? ', [for (var i = 0; i < 10; i++) 'Day $i']);
    expect(poll.message.split('\n').first, '📊 When shall we?');
    final back = Poll.parse(poll.message)!;
    expect(back.question, 'When shall we?');
    expect(back.options, poll.options);
    expect([for (var i = 0; i < 10; i++) back.voted(Poll.vote(i))], [for (var i = 0; i < 10; i++) i]);
  });

  test('votes from other apps count, other reactions do not', () {
    const poll = Poll('?', ['a', 'b']);
    expect(poll.voted('2\u{20E3}'), 1);
    expect(poll.voted('3️⃣'), isNull);
    expect(poll.voted('👍'), isNull);
  });

  test('other messages are not polls', () {
    for (final text in ['📊 Numbers are in', '📊 A\n1️⃣ x', '📊 A\n1️⃣ x\n3️⃣ y', '📊 A\n1️⃣ x\ny', '📊 \n1️⃣ x\n2️⃣ y', '1️⃣ x\n2️⃣ y', '📊 A\n1️⃣ x\n2️⃣ ']) {
      expect(Poll.parse(text), isNull, reason: text);
    }
  });
}
