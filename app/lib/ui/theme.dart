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

ThemeData appTheme(Look look, Brightness b) {
  final (scheme, chat) = _looks(look, dark: b == Brightness.dark);
  return ThemeData(
    colorScheme: scheme,
    cardTheme: const CardThemeData(elevation: 0, margin: EdgeInsets.zero),
    extensions: [chat],
  );
}

(ColorScheme, ChatLook) _looks(Look look, {required bool dark}) {
  switch (look) {
    case Look.classic:
      final s = dark ? _dark : ColorScheme.fromSeed(seedColor: _seed);
      return (
        s,
        ChatLook(mine: [s.primaryContainer], onMine: s.onPrimaryContainer, theirs: s.surfaceContainerHigh, onTheirs: s.onSurface),
      );
    case Look.aurora:
      return (
        _scheme(const Color(0xFF6F4BE0), dark ? const Color(0xFF17152B) : const Color(0xFFFAF8FF), dark: dark),
        ChatLook(
          mine: const [Color(0xFF6A3FD6), Color(0xFF0F7480)],
          onMine: Colors.white,
          theirs: dark ? const Color(0xFF2C2A4A) : Colors.white,
          onTheirs: dark ? const Color(0xFFE9E6FF) : const Color(0xFF1E1B2E),
          radius: 20,
          tail: true,
          background: dark ? const [Color(0xFF1D1740), Color(0xFF0D2430)] : const [Color(0xFFECE4FF), Color(0xFFD9F3F0)],
        ),
      );
    case Look.paper:
      return (
        _scheme(const Color(0xFF8A5A2B), dark ? const Color(0xFF221E18) : const Color(0xFFFAF4E6), dark: dark),
        ChatLook(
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
      return (
        _scheme(const Color(0xFF2FBF71), dark ? const Color(0xFF0B0F0C) : const Color(0xFFF4F7F3), dark: dark),
        ChatLook(
          mine: [dark ? const Color(0xFF10301C) : const Color(0xFFDDF2E1)],
          onMine: dark ? const Color(0xFFB8F5CB) : const Color(0xFF0F3D22),
          mineEdge: dark ? const Color(0xFF2FBF71) : const Color(0xFF2E8B57),
          theirs: dark ? const Color(0xFF121814) : Colors.white,
          onTheirs: dark ? const Color(0xFFC9DCCF) : const Color(0xFF1B2A20),
          theirsEdge: dark ? const Color(0xFF35473B) : const Color(0xFFB9CABD),
          radius: 2,
          background: [dark ? const Color(0xFF0B0F0C) : const Color(0xFFF4F7F3)],
          pattern: Pattern.grid,
          fixedWidth: true,
        ),
      );
    case Look.sunset:
      return (
        _scheme(const Color(0xFFE8506A), dark ? const Color(0xFF241619) : const Color(0xFFFFF7F4), dark: dark),
        ChatLook(
          mine: const [Color(0xFFC2452B), Color(0xFFB02A6B)],
          onMine: Colors.white,
          theirs: dark ? const Color(0xFF42292F) : Colors.white,
          onTheirs: dark ? const Color(0xFFFBE4E2) : const Color(0xFF35191D),
          radius: 22,
          background: dark ? const [Color(0xFF331C16), Color(0xFF2C1426)] : const [Color(0xFFFFE6D3), Color(0xFFFFD6E3)],
        ),
      );
  }
}

/// Material's colours for [seed], on our own [surface].
ColorScheme _scheme(Color seed, Color surface, {required bool dark}) {
  final s = ColorScheme.fromSeed(seedColor: seed, brightness: dark ? Brightness.dark : Brightness.light);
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

/// Green, orange and red for the answers to a permission prompt. Orange for
/// "always", which allows more than this once.
ButtonStyle answerStyle(BuildContext context, Answer a) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return FilledButton.styleFrom(
    backgroundColor: switch (a) {
      Answer.yes => stateColor(context, SessionState.busy),
      // The same in both: dark enough for white text, orange is brown.
      Answer.always => const Color(0xFFFFB02E),
      Answer.no => dark ? const Color(0xFFFF7A70) : const Color(0xFFB3261E),
    },
    foregroundColor: dark || a == Answer.always ? Colors.black : Colors.white,
  );
}

Color severityColor(BuildContext context, String severity) => switch (severity) {
      'critical' => Theme.of(context).colorScheme.error,
      'warning' => stateColor(context, SessionState.idle),
      _ => Theme.of(context).colorScheme.outline,
    };
