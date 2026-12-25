import 'package:client/ui/looks.dart';
import 'package:client/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

double contrast(Color a, Color b) {
  final (x, y) = (a.computeLuminance() + 0.05, b.computeLuminance() + 0.05);
  return x > y ? x / y : y / x;
}

void main() {
  for (final look in Look.values) {
    for (final b in Brightness.values) {
      test('${look.name}, ${b.name}: everything can be read', () {
        final theme = appTheme(look, b);
        final chat = theme.extension<ChatLook>()!;
        final s = theme.colorScheme;
        void legible(String what, Color ink, Color on, [double least = 4.5]) =>
            expect(contrast(ink, on), greaterThanOrEqualTo(least), reason: what);
        for (final c in [...chat.mine, if (chat.mine.length == 2) Color.lerp(chat.mine.first, chat.mine.last, 0.5)!]) {
          legible('mine', chat.onMine, c);
          // The time is fainter.
          legible('time, mine', Color.alphaBlend(chat.onMine.withValues(alpha: 0.75), c), c, 3);
        }
        legible('theirs', chat.onTheirs, chat.theirs);
        legible('time, theirs', Color.alphaBlend(chat.onTheirs.withValues(alpha: 0.75), chat.theirs), chat.theirs, 3);
        legible('who, in a group', s.primary, chat.theirs);
        for (final c in [s.surface, s.surfaceContainer, ...chat.background]) {
          legible('text', s.onSurface, c);
          legible('muted text', s.onSurfaceVariant, c);
          legible('buttons beside a message', s.outline, c, 3);
        }
      });
    }
  }

  test('a tail sticks out on its own side only', () {
    const r = Rect.fromLTWH(0, 0, 100, 40);
    Rect bounds(TextDirection? tail) => BubbleShape(radius: 20, tail: tail).getOuterPath(r).getBounds();
    expect(bounds(null), r);
    expect(bounds(TextDirection.ltr), const Rect.fromLTRB(0, 0, 107, 40));
    expect(bounds(TextDirection.rtl), const Rect.fromLTRB(-7, 0, 100, 40));
  });
}
