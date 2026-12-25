import 'dart:math';

import 'package:flutter/material.dart';

import 'looks.dart';
import 'theme.dart';

/// Backgrounds that go well with [bubbles], the best first.
List<Backdrop> backdropsFor(BubbleColours bubbles) => _best([...Look.values, ...Scene.values], (b) => _match(bubbles, b));

/// Bubble colours that go well with [background], the best first.
List<BubbleColours> bubblesFor(Backdrop background) => _best([...Look.values, ...Tint.values], (b) => _match(b, background));

List<T> _best<T>(List<T> all, double Function(T) match) {
  final scores = {for (final (i, x) in all.indexed) x: match(x) - i / 1000}; // equal ones stay in order
  return ([...all]..sort((a, b) => scores[b]!.compareTo(scores[a]!))).take(4).toList();
}

/// From 0 to 1, by the light colours, so that it is the same in the dark.
double _match(BubbleColours bubbles, Backdrop background) {
  // Made for each other.
  if (identical(bubbles, background)) return 1;
  final mine = appTheme(Style(bubbles: bubbles), Brightness.light).extension<ChatLook>()!.mine;
  final behind = appTheme(Style(background: background), Brightness.light).extension<ChatLook>()!.background;
  double most(Iterable<double> of) => of.reduce(max);
  double mean(Iterable<double> of) => of.reduce((a, b) => a + b) / of.length;
  if (behind.isEmpty) return _neutral;
  return (mean(mine.map((m) => most(behind.map((b) => _pair(m, b))))) + mean(behind.map((b) => most(mine.map((m) => _pair(m, b)))))) / 2;
}

/// Anything goes with a grey.
const _neutral = 0.55;

/// Neighbours on the colour wheel go best together, then opposites.
double _pair(Color a, Color b) {
  double strength(Color c) => max(c.r, max(c.g, c.b)) - min(c.r, min(c.g, c.b));
  if (strength(a) < 0.035 || strength(b) < 0.035) return _neutral;
  final apart = (HSVColor.fromColor(a).hue - HSVColor.fromColor(b).hue).abs();
  final d = min(apart, 360 - apart);
  return max(0, max(1 - d / 75, 0.7 * (1 - (180 - d) / 40)));
}
