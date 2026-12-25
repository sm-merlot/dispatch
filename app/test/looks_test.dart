import 'dart:convert';

import 'package:client/ui/looks.dart';
import 'package:client/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final look in Look.values) {
    for (final b in Brightness.values) {
      test('${look.name}, ${b.name}: everything can be read', () {
        final theme = appTheme(Style(look: look), b);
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
        legible('who, in a group', chat.accent, chat.theirs);
        for (final c in [s.surface, s.surfaceContainer, ...chat.background]) {
          legible('text', s.onSurface, c);
          legible('muted text', s.onSurfaceVariant, c);
          legible('buttons beside a message', s.outline, c, 3);
        }
        // On the background of another theme too.
        for (final other in Look.values) {
          for (final c in appTheme(Style(look: look, background: other), b).extension<ChatLook>()!.background) {
            legible('text on ${other.name}', s.onSurface, c);
            legible('muted text on ${other.name}', s.onSurfaceVariant, c);
            legible('buttons on ${other.name}', s.outline, c, 3);
          }
        }
      });
    }
  }

  test('bubbles stand out from every background', () {
    for (final b in Brightness.values) {
      for (final look in Look.values) {
        for (final bubbles in Look.values) {
          for (final background in Look.values) {
            final theme = appTheme(Style(look: look, bubbles: bubbles, background: background), b);
            final chat = theme.extension<ChatLook>()!;
            for (final c in chat.background.isEmpty ? [theme.colorScheme.surface] : chat.background) {
              final where = '${b.name} ${look.name}, ${bubbles.name} on ${background.name}';
              expect(chat.theirsEdge != null || contrast(chat.theirs, c) >= 1.06, isTrue, reason: where);
              expect(chat.mineEdge != null || chat.mine.every((m) => contrast(m, c) >= 1.06), isTrue, reason: where);
            }
          }
        }
      }
    }
  });

  test('parts of a theme come from others', () {
    const style = Style(look: Look.terminal, bubbles: Look.candy, background: Look.ocean, shape: Shape.tailed);
    ChatLook of(Style s) => appTheme(s, Brightness.light).extension<ChatLook>()!;
    final (mixed, own, candy, ocean) = (of(style), of(const Style(look: Look.terminal)), of(const Style(look: Look.candy)), of(const Style(look: Look.ocean)));
    expect([mixed.mine, mixed.accent, mixed.background, mixed.pattern], [candy.mine, candy.accent, ocean.background, ocean.pattern]);
    expect((mixed.radius, mixed.tail, mixed.fixedWidth, own.tail), (18, true, true, false));
    expect(Style.fromJson(jsonDecode(jsonEncode(style))), style);
    expect(Style.fromJson({'look': 'none', 'shape': 'star'}), const Style());
    expect((style.title, const Style(look: Look.mono).title), ('Terminal, changed', 'Mono'));
  });

  test('a tail sticks out on its own side only', () {
    const r = Rect.fromLTWH(0, 0, 100, 40);
    Rect bounds(TextDirection? tail) => BubbleShape(radius: 20, tail: tail).getOuterPath(r).getBounds();
    expect(bounds(null), r);
    expect(bounds(TextDirection.ltr), const Rect.fromLTRB(0, 0, 107, 40));
    expect(bounds(TextDirection.rtl), const Rect.fromLTRB(-7, 0, 100, 40));
  });
}
