import 'package:flutter/material.dart';

import '../api/models.dart';

const _seed = Color(0xFF3F4CB8);

ThemeData appTheme(Brightness b) => ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: _seed, brightness: b),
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

Color severityColor(BuildContext context, String severity) => switch (severity) {
      'critical' => Theme.of(context).colorScheme.error,
      'warning' => stateColor(context, SessionState.idle),
      _ => Theme.of(context).colorScheme.outline,
    };
