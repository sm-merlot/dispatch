import 'dart:convert';

import 'package:client/chat/shared_theme.dart';
import 'package:client/chat/state.dart';
import 'package:client/ui/looks.dart';
import 'package:client/ui/matches.dart';
import 'package:client/ui/theme.dart';
import 'package:client/xmpp/link.dart' show ChatAccount;
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Accounts implements AccountStore {
  _Accounts(this.addresses);
  final List<String> addresses;
  @override
  Future<List<ChatAccount>> load() async => [for (final a in addresses) ChatAccount(address: a, password: '')];
  @override
  Future<void> save(List<ChatAccount> accounts) async {}
}

void main() {
  for (final look in Look.values) {
    for (final b in Brightness.values) {
      test('${look.name}, ${b.name}: everything can be read', () {
        final theme = appTheme(Style(look: look), b);
        final chat = theme.extension<ChatLook>()!;
        final s = theme.colorScheme;
        void legible(String what, Color ink, Color on, [double least = 4.5]) =>
            expect(contrast(ink, on), greaterThanOrEqualTo(least), reason: what);
        void bubbles(String of, ChatLook chat) {
          final all = chat.mine;
          for (final c in [...all, for (var i = 1; i < all.length; i++) Color.lerp(all[i - 1], all[i], 0.5)!]) {
            legible('$of mine', chat.onMine, c);
            // The time is fainter.
            legible('$of time, mine', Color.alphaBlend(chat.onMine.withValues(alpha: 0.75), c), c, 3);
          }
          legible('$of theirs', chat.onTheirs, chat.theirs);
          legible('$of time, theirs', Color.alphaBlend(chat.onTheirs.withValues(alpha: 0.75), chat.theirs), chat.theirs, 3);
          legible('$of who, in a group', chat.accent, chat.theirs);
          final each = [for (var i = 0; i < 10; i++) chat.byPerson(i)];
          for (final (i, one) in each.indexed) {
            legible('$of text of person $i', one.onTheirs, one.theirs);
            legible('$of name of person $i', one.accent, one.theirs);
            for (final c in all) {
              legible('$of person $i quoted in mine', personInk(i, all.first), c, 3);
            }
          }
          expect({for (final one in each) one.accent}, hasLength(10), reason: of);
        }

        bubbles('own', chat);
        for (final tint in Tint.values) {
          bubbles(tint.name, appTheme(Style(look: look, bubbles: tint), b).extension<ChatLook>()!);
        }
        for (final c in [s.surface, s.surfaceContainer, ...chat.background]) {
          legible('text', s.onSurface, c);
          legible('muted text', s.onSurfaceVariant, c);
          legible('buttons beside a message', s.outline, c, 3);
        }
        // On the background of another theme too.
        for (final Backdrop other in [...Look.values, ...Scene.values]) {
          for (final c in appTheme(Style(look: look, background: other), b).extension<ChatLook>()!.background) {
            legible('text on ${other.name}', s.onSurface, c);
            legible('muted text on ${other.name}', s.onSurfaceVariant, c);
            legible('buttons on ${other.name}', s.outline, c, 3);
          }
        }
      });
    }
  }

  test('each in a group has their own colour', () {
    final ten = [for (var i = 0; i < 10; i++) 'p$i@example.net'];
    final all = personColours(ten);
    expect(all.values.toSet(), hasLength(10));
    expect(personColours(ten.reversed), all);
    expect(personColours([...ten, 'x@example.net', 'y@example.net']), hasLength(12));
    expect(personColours(const []), isEmpty);
  });

  test('bubbles stand out from every background', () {
    for (final b in Brightness.values) {
      for (final look in Look.values) {
        for (final BubbleColours bubbles in [...Look.values, ...Tint.values]) {
          for (final Backdrop background in [...Look.values, ...Scene.values]) {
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

  test('colours that go well together', () {
    expect(backdropsFor(Tint.sky), [Look.ocean, Scene.blue, Scene.waves, Look.nordic]);
    expect(bubblesFor(Scene.zigzag).take(3), [Tint.lavender, Tint.grape, Tint.berry]);
    // A ready theme's own come first.
    for (final look in Look.values) {
      expect((backdropsFor(look).first, bubblesFor(look).first), (look, look));
    }
  });

  test('parts of a theme come from others', () {
    const style = Style(look: Look.terminal, bubbles: Look.candy, background: Look.ocean, shape: Shape.tailed);
    ChatLook of(Style s) => appTheme(s, Brightness.light).extension<ChatLook>()!;
    final (mixed, own, candy, ocean) = (of(style), of(const Style(look: Look.terminal)), of(const Style(look: Look.candy)), of(const Style(look: Look.ocean)));
    expect([mixed.mine, mixed.accent, mixed.background, mixed.pattern], [candy.mine, candy.accent, ocean.background, ocean.pattern]);
    expect((mixed.radius, mixed.tail, mixed.lettering, own.tail), (18, true, Lettering.typewriter, false));
    expect(Style.fromJson(jsonDecode(jsonEncode(style))), style);
    expect(Style.fromJson({'look': 'none', 'shape': 'star', 'font': 'x', 'bubbles': 'hearts', 'background': 'mint'}), const Style());
    const more = Style(bubbles: Tint.rainbow, background: Scene.hearts, lettering: Lettering.serif);
    expect(Style.fromJson(jsonDecode(jsonEncode(more))), more);
    final trees = more.copyWith(motif: Pattern.trees);
    expect((Style.fromJson(jsonDecode(jsonEncode(trees))), of(trees).pattern, listEquals(of(trees).background, of(more).background)), (trees, Pattern.trees, true));
    expect((of(more).pattern, of(more).mine.length, of(more).text(Colors.black).fontFamily), (Pattern.hearts, 5, 'Lora'));
    // They are kept by name, in the same place.
    for (final all in [[...Look.values, ...Tint.values], [...Look.values, ...Scene.values]]) {
      expect({for (final v in all) v.name}, hasLength(all.length));
    }
    expect((style.ready, const Style(look: Look.mono).ready), (false, true));
  });

  test('a theme in a message', () {
    const style = Style(look: Look.ocean, bubbles: Tint.berry, background: Scene.dawn, motif: Pattern.fish, shape: Shape.tailed, lettering: Lettering.serif);
    final text = style.shared('Beach').message;
    expect(text, '🎨 Beach\ntheme: ocean, bubbles: berry, background: dawn, motif: fish, shape: tailed, font: serif');
    expect(Style.fromShared(SharedTheme.parse(text)!), style);
    // Emojis, with or without what gives them their colours.
    final tacos = Style(motif: Emojis(const ['🌮', '🌶️', '👩‍🍳']));
    expect(tacos.shared('Tacos').message, '🎨 Tacos\ntheme: classic, motif: 🌮🌶️👩‍🍳');
    expect(Style.fromShared(SharedTheme.parse('🎨 Tacos\ntheme: classic, motif: 🌮🌶👩🏽‍🍳')!), tacos);
    expect([for (final no in ['', 'x', '🌮x', 3, null]) Emojis.from(no)], everyElement(isNull));
    expect(Emojis.from('🐶🐱🐭🐹🐰🦊')!.all, ['🐶', '🐱', '🐭', '🐹', '🐰']);
    // What this version doesn't know is the theme's own.
    expect(Style.fromShared(SharedTheme.parse('🎨 X\nTheme: Paper , motif:unicorns')!), const Style(look: Look.paper));
    for (final no in ['🎨 Beach', '🎨 I painted\nthe wall, today', '🎨 X\nmotif: fish', '🎨 X\ntheme: ocean, price: 3', '🎨 X\ntheme: ocean\nmore', 'theme: ocean', '🎨 \ntheme: ocean']) {
      expect(SharedTheme.parse(no), isNull, reason: no);
    }
  });

  test('a tail sticks out on its own side only', () {
    const r = Rect.fromLTWH(0, 0, 100, 40);
    Rect bounds(TextDirection? tail) => BubbleShape(radius: 20, tail: tail).getOuterPath(r).getBounds();
    expect(bounds(null), r);
    expect(bounds(TextDirection.ltr), const Rect.fromLTRB(0, 0, 107, 40));
    expect(bounds(TextDirection.rtl), const Rect.fromLTRB(-7, 0, 100, 40));
  });

  group('the same on all devices', () {
    const me = 'me@example.org';
    const beach = Style(look: Look.ocean, motif: Pattern.fish), other = Style(look: Look.candy, shape: Shape.square);
    Future<ChosenLook> device([Map<String, Object> kept = const {}, List<String> accounts = const []]) async {
      SharedPreferences.setMockInitialValues(kept);
      final c = ProviderContainer(overrides: [accountStoreProvider.overrideWithValue(_Accounts(accounts))]);
      await c.read(accountsProvider.future);
      addTearDown(c.dispose);
      await c.read(lookProvider.future);
      return c.read(lookProvider.notifier);
    }

    Future<Chosen> now(ChosenLook d) => d.future;

    test('the first device brings its own, the next ones get them', () async {
      final a = await device();
      expect(await a.meet(me, null), isNull); // nothing chosen, nothing to say
      await a.setMode(ThemeMode.dark);
      expect(a.unsent, isFalse); // each device has its own
      await a.add((name: 'Beach & <co>', style: beach));
      await a.set(other, chat: 'home');
      final put = (await a.meet(me, null))!;
      expect(put.text, isNot(contains('dark')));
      await a.sent(put.change);
      expect(await a.meet(me, put.text), isNull);

      final b = await device();
      expect(await b.meet(me, put.text), isNull);
      final got = await now(b);
      expect((got.style, got.chats['home'], got.mode), (beach, other, ThemeMode.system));
      expect(got.own.map((o) => o.name), contains('Beach & <co>'));
    });

    test('at first nothing made on either is lost', () async {
      final b = await device({
        'look_style': jsonEncode(other),
        'look_chats': jsonEncode({'home': other, 'ana': const Style(look: Look.mono)}),
        'look_own': jsonEncode([{'name': 'My theme', 'style': other}]),
      });
      final theirs = jsonEncode({'style': beach, 'chats': {'home': beach}, 'own': [{'name': 'My theme', 'style': beach}]});
      final put = (await b.meet(me, theirs))!;
      final got = await now(b);
      expect(got.style, beach);
      expect(got.chats, {'home': beach, 'ana': const Style(look: Look.mono)});
      expect(got.own, [(name: 'My theme', style: beach), (name: 'My theme 2', style: other)]);
      await b.sent(put.change);
      // From then on what another device deletes is gone here too.
      final less = jsonEncode({'style': beach, 'chats': {}, 'own': [{'name': 'My theme', 'style': beach}]});
      expect(await b.meet(me, less), isNull);
      expect(((await now(b)).own.length, (await now(b)).chats.length), (1, 0));
    });

    test('what was changed while offline goes out, also after a restart', () async {
      final a = await device({'look_account': me, 'look_unsent': true, 'look_style': jsonEncode(other)});
      final put = (await a.meet(me, jsonEncode({'style': beach, 'chats': {}, 'own': []})))!;
      expect(put.text, contains('candy'));
      await a.set(const Style(look: Look.mono)); // while it was on its way
      await a.sent(put.change);
      expect(a.unsent, isTrue);
      expect((await a.meet(me, put.text))!.text, contains('mono'));
    });

    test('two accounts on one device keep theirs apart', () async {
      final a = await device(const {}, [me, 'you@example.org']);
      expect(await a.meet(me, null), isNull);
      await a.set(beach);
      await a.set(other, chat: 'home');
      await a.turnTo('you@example.org'); // without a connection
      expect(((await now(a)).style, (await now(a)).chats.length, a.unsent), (const Style(), 0, false));
      await a.set(other);
      final put = (await a.meet('you@example.org', null))!;
      await a.sent(put.change);
      await a.turnTo(me);
      final got = await now(a);
      expect((got.style, got.chats['home'], a.unsent), (beach, other, true)); // still to be sent
      await a.turnTo('you@example.org');
      expect(((await now(a)).style, a.unsent), (other, false));
    });

    test('another account has its own', () async {
      final a = await device({'look_account': 'you@example.org', 'look_unsent': true, 'look_style': jsonEncode(other), 'look_mode': 'dark'});
      expect(await a.meet(me, null), isNull);
      final got = await now(a);
      expect((got.style, got.own.length, got.mode), (const Style(), 0, ThemeMode.dark));
    });
  });
}
