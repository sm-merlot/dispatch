import 'package:flutter/material.dart';

import '../api/models.dart';
import '../chat/client.dart';
import 'looks.dart';

const _seed = Color(0xFF3F4CB8);

/// Softer than Material's own, whose background is close to black.
final _dark = ColorScheme.fromSeed(seedColor: _seed, brightness: Brightness.dark).copyWith(
  surface: const Color(0xFF1E1F26),
  surfaceDim: const Color(0xFF1E1F26),
  surfaceContainerLowest: const Color(0xFF17181E),
  surfaceContainerLow: const Color(0xFF24252D),
  surfaceContainer: const Color(0xFF2A2B34),
  surfaceContainerHigh: const Color(0xFF34353F),
  surfaceContainerHighest: const Color(0xFF3F404B),
  surfaceBright: const Color(0xFF454651),
);

final _made = <(Style, Brightness), ThemeData>{};

/// Kept: working out the colours takes a while, and chats can each have their own.
ThemeData appTheme(Style style, Brightness b) => _made[(style, b)] ??= () {
      final dark = b == Brightness.dark;
      final (scheme, chat) = _looks(style.look, dark: dark);
      return ThemeData(
        colorScheme: scheme,
        // Only where the system has none by itself: the pictures for the stores.
        fontFamilyFallback: const [if (bool.hasEnvironment('EMOJI_FONT')) String.fromEnvironment('EMOJI_FONT')],
        cardTheme: const CardThemeData(elevation: 0, margin: EdgeInsets.zero),
        extensions: [
          chat.mixed(
            bubbles: switch (style.bubbles) {
              null => chat,
              final Look l => _looks(l, dark: dark).$2,
              final Tint t => _tinted(t, dark: dark),
            },
            motif: style.motif,
            background: switch (style.background) {
              null => chat.behind,
              final Look l => _looks(l, dark: dark).$2.behind,
              final Scene s => ([for (final c in dark ? s.dark : s.light) Color(c)], s.pattern),
            },
            surface: scheme.surface,
            shape: style.shape,
            lettering: style.lettering,
          ),
        ],
      );
    }();

/// Bubbles of a colour: the others' have a hint of it.
ChatLook _tinted(Tint tint, {required bool dark}) {
  final mine = [for (final c in tint.colours) Color(c)];
  return ChatLook(
    mine: mine,
    onMine: tint.darkInk ? const Color(0xFF1D1B20) : Colors.white,
    theirs: Color.lerp(dark ? const Color(0xFF2B2B31) : Colors.white, mine.first, dark ? 0.1 : 0.04)!,
    onTheirs: dark ? const Color(0xFFF0EEF2) : const Color(0xFF1D1B20),
    accent: ColorScheme.fromSeed(seedColor: mine.first, brightness: dark ? Brightness.dark : Brightness.light).primary,
  );
}

(ColorScheme, ChatLook) _looks(Look look, {required bool dark}) {
  Color pick(int light, int night) => Color(dark ? night : light);
  switch (look) {
    case Look.classic:
      final s = dark ? _dark : ColorScheme.fromSeed(seedColor: _seed);
      return (
        s,
        ChatLook(mine: [s.primaryContainer], onMine: s.onPrimaryContainer, theirs: s.surfaceContainerHigh, onTheirs: s.onSurface, accent: s.primary),
      );
    case Look.aurora:
      final s = _scheme(const Color(0xFF6F4BE0), dark ? const Color(0xFF17152B) : const Color(0xFFFAF8FF), dark: dark);
      return (
        s,
        ChatLook(
          accent: s.primary,
          mine: const [Color(0xFF6A3FD6), Color(0xFF0F7480)],
          onMine: Colors.white,
          theirs: dark ? const Color(0xFF2C2A4A) : Colors.white,
          onTheirs: dark ? const Color(0xFFE9E6FF) : const Color(0xFF1E1B2E),
          radius: 20,
          tail: true,
          background: dark ? const [Color(0xFF1D1740), Color(0xFF0D2430)] : const [Color(0xFFECE4FF), Color(0xFFD9F3F0)],
          pattern: Pattern.stars,
        ),
      );
    case Look.paper:
      final s = _scheme(const Color(0xFF8A5A2B), dark ? const Color(0xFF221E18) : const Color(0xFFFAF4E6), dark: dark);
      return (
        s,
        ChatLook(
          accent: s.primary,
          mine: [dark ? const Color(0xFF4A3D28) : const Color(0xFFEADDBE)],
          onMine: dark ? const Color(0xFFF3E9D5) : const Color(0xFF2E2618),
          mineEdge: dark ? const Color(0xFF75633F) : const Color(0xFFB9A376),
          theirs: dark ? const Color(0xFF2E2921) : const Color(0xFFFFFDF6),
          onTheirs: dark ? const Color(0xFFEDE4D3) : const Color(0xFF2E2618),
          theirsEdge: dark ? const Color(0xFF4F473A) : const Color(0xFFD8CBAE),
          radius: 6,
          background: [dark ? const Color(0xFF221E18) : const Color(0xFFFAF4E6)],
          pattern: Pattern.rules,
        ),
      );
    case Look.terminal:
      final s = _scheme(const Color(0xFF2FBF71), dark ? const Color(0xFF0B0F0C) : const Color(0xFFF4F7F3), dark: dark);
      return (
        s,
        ChatLook(
          accent: s.primary,
          mine: [dark ? const Color(0xFF10301C) : const Color(0xFFDDF2E1)],
          onMine: dark ? const Color(0xFFB8F5CB) : const Color(0xFF0F3D22),
          mineEdge: dark ? const Color(0xFF2FBF71) : const Color(0xFF2E8B57),
          theirs: dark ? const Color(0xFF121814) : Colors.white,
          onTheirs: dark ? const Color(0xFFC9DCCF) : const Color(0xFF1B2A20),
          theirsEdge: dark ? const Color(0xFF35473B) : const Color(0xFFB9CABD),
          radius: 2,
          background: [dark ? const Color(0xFF0B0F0C) : const Color(0xFFF4F7F3)],
          pattern: Pattern.grid,
          lettering: Lettering.typewriter,
        ),
      );
    case Look.sunset:
      final s = _scheme(const Color(0xFFE8506A), dark ? const Color(0xFF241619) : const Color(0xFFFFF7F4), dark: dark);
      return (
        s,
        ChatLook(
          accent: s.primary,
          mine: const [Color(0xFFC2452B), Color(0xFFB02A6B)],
          onMine: Colors.white,
          theirs: dark ? const Color(0xFF42292F) : Colors.white,
          onTheirs: dark ? const Color(0xFFFBE4E2) : const Color(0xFF35191D),
          radius: 22,
          background: dark ? const [Color(0xFF331C16), Color(0xFF2C1426)] : const [Color(0xFFFFE6D3), Color(0xFFFFD6E3)],
          pattern: Pattern.clouds,
        ),
      );
    case Look.ocean:
      final s = _scheme(const Color(0xFF1273B8), pick(0xFFF3F9FD, 0xFF0E1B26), dark: dark);
      return (
        s,
        ChatLook(
          accent: s.primary,
          mine: const [Color(0xFF1565A8), Color(0xFF0B7285)],
          onMine: Colors.white,
          theirs: pick(0xFFFFFFFF, 0xFF1C3344),
          onTheirs: pick(0xFF10293A, 0xFFDCEDF8),
          radius: 18,
          tail: true,
          background: [pick(0xFFDDF0FA, 0xFF0C2233), pick(0xFFC9E6EE, 0xFF08262B)],
          pattern: Pattern.waves,
        ),
      );
    case Look.forest:
      final s = _scheme(const Color(0xFF3F7D3A), pick(0xFFF6F8F0, 0xFF161C14), dark: dark);
      return (
        s,
        ChatLook(
          accent: s.primary,
          mine: [pick(0xFF2F6B3C, 0xFF2C5C37)],
          onMine: Colors.white,
          theirs: pick(0xFFFFFFFF, 0xFF283325),
          onTheirs: pick(0xFF1C2A18, 0xFFE3EBDD),
          radius: 12,
          background: [pick(0xFFE9F0DD, 0xFF1A2317), pick(0xFFDBE8D0, 0xFF12200F)],
          pattern: Pattern.trees,
        ),
      );
    case Look.nordic:
      final s = _scheme(const Color(0xFF5E81AC), pick(0xFFF3F5F9, 0xFF2B303B), dark: dark);
      return (
        s,
        ChatLook(
          accent: s.primary,
          mine: [pick(0xFF486A94, 0xFF45618A)],
          onMine: Colors.white,
          theirs: pick(0xFFFFFFFF, 0xFF3B4252),
          onTheirs: pick(0xFF2E3440, 0xFFECEFF4),
          radius: 10,
          background: [pick(0xFFE5E9F0, 0xFF2B303B)],
          pattern: Pattern.snow,
        ),
      );
    case Look.candy:
      final s = _scheme(const Color(0xFFD6409F), pick(0xFFFFF7FC, 0xFF24172A), dark: dark);
      return (
        s,
        ChatLook(
          accent: s.primary,
          mine: [pick(0xFFFFC4E4, 0xFF8C2F73), pick(0xFFD9CCFF, 0xFF5B3FA3)],
          onMine: pick(0xFF43143A, 0xFFFFFFFF),
          theirs: pick(0xFFFFFFFF, 0xFF3A2844),
          onTheirs: pick(0xFF38183A, 0xFFF9E6F7),
          radius: 24,
          background: [pick(0xFFFFE9F5, 0xFF2D1A34), pick(0xFFE8F3FF, 0xFF1B1C38)],
          pattern: Pattern.hearts,
        ),
      );
    case Look.mono:
      final s = _scheme(const Color(0xFF6B6B6B), pick(0xFFFFFFFF, 0xFF000000), dark: dark, variant: DynamicSchemeVariant.monochrome);
      return (
        s,
        ChatLook(
          accent: s.primary,
          mine: [pick(0xFF111111, 0xFFF2F2F2)],
          onMine: pick(0xFFFFFFFF, 0xFF000000),
          theirs: pick(0xFFF1F1F1, 0xFF1C1C1C),
          onTheirs: pick(0xFF000000, 0xFFFFFFFF),
          radius: 18,
          background: [pick(0xFFFFFFFF, 0xFF000000)],
        ),
      );
  }
}

/// Material's colours for [seed], on our own [surface].
ColorScheme _scheme(Color seed, Color surface, {required bool dark, DynamicSchemeVariant variant = DynamicSchemeVariant.tonalSpot}) {
  final s = ColorScheme.fromSeed(seedColor: seed, dynamicSchemeVariant: variant, brightness: dark ? Brightness.dark : Brightness.light);
  Color up(double by) => Color.lerp(surface, s.onSurface, by)!;
  return s.copyWith(
    surface: surface,
    surfaceDim: surface,
    surfaceContainerLowest: dark ? Color.lerp(surface, Colors.black, 0.25)! : Color.lerp(surface, Colors.white, 0.6)!,
    surfaceContainerLow: up(0.03),
    surfaceContainer: up(0.06),
    surfaceContainerHigh: up(0.1),
    surfaceContainerHighest: up(0.15),
    surfaceBright: dark ? up(0.2) : surface,
  );
}

/// The icon's green and orange, darker on a light background to stay legible.
Color stateColor(BuildContext context, SessionState s) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return switch (s) {
    SessionState.busy => dark ? const Color(0xFF3EDC97) : const Color(0xFF12784A),
    SessionState.idle => dark ? const Color(0xFFFFB02E) : const Color(0xFF8F5600),
    SessionState.offline => Theme.of(context).colorScheme.outline,
  };
}

/// The same green for what went well, and a red for what did not, whatever the
/// theme.
Color goodColor(BuildContext context) => stateColor(context, SessionState.busy);
Color badColor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark ? const Color(0xFFFF7A70) : const Color(0xFFB3261E);

/// A blue for what is going on: orange is for the idle ones.
Color runningColor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark ? const Color(0xFF5AB4FF) : const Color(0xFF0969DA);

/// Green, orange and red for the answers to a permission prompt. Orange for
/// "always", which allows more than this once.
ButtonStyle answerStyle(BuildContext context, Answer a) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return FilledButton.styleFrom(
    backgroundColor: switch (a) {
      Answer.yes => goodColor(context),
      // The same in both: dark enough for white text, orange is brown.
      Answer.always => const Color(0xFFFFB02E),
      Answer.no => badColor(context),
    },
    foregroundColor: dark || a == Answer.always ? Colors.black : Colors.white,
  );
}

Color severityColor(BuildContext context, String severity) => switch (severity) {
      'critical' => Theme.of(context).colorScheme.error,
      'warning' => stateColor(context, SessionState.idle),
      _ => Theme.of(context).colorScheme.outline,
    };
