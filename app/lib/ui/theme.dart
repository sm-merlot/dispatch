import 'package:flutter/material.dart';

import '../api/models.dart';
import '../chat/client.dart';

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

ThemeData appTheme(Brightness b) => ThemeData(
      colorScheme: b == Brightness.dark ? _dark : ColorScheme.fromSeed(seedColor: _seed),
      cardTheme: const CardThemeData(elevation: 0, margin: EdgeInsets.zero),
    );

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
