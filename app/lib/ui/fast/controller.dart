import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gamepads/gamepads.dart';

import '../../games/brawl.dart' show Press;
import 'controls.dart';

/// The buttons of a controller that do something in a game, by their place:
/// each maker calls them something else.
enum Pad {
  south({GamepadButton.a}, 'A', Icons.close),
  east({GamepadButton.b}, 'B', Icons.circle_outlined),
  west({GamepadButton.x}, 'X', Icons.square_outlined),
  north({GamepadButton.y}, 'Y', Icons.change_history),
  left({GamepadButton.leftBumper, GamepadButton.leftTrigger}, 'L', null),
  right({GamepadButton.rightBumper, GamepadButton.rightTrigger}, 'R', null);

  const Pad(this.buttons, this.letter, this.sign);
  final Set<GamepadButton> buttons;
  final String letter;

  /// What is on it on a PlayStation controller.
  final IconData? sign;
}

/// What one can do with it while a menu is open.
enum PadMenu { pause, choose, back, next, previous }

/// Listens to the controllers while a game is on, and puts what they do into
/// [pressed].
class Controller {
  Controller(this.pressed, {required this.buttons, required this.onMenu, required this.onGone}) {
    _all = [Gamepads.normalizedEvents.listen(_event), Gamepads.onDisconnected.listen((_) => _gone())];
    _awake(true);
  }

  final Pressed pressed;
  final List<ArenaButton> Function() buttons;
  final void Function(PadMenu what) onMenu;
  final VoidCallback onGone;
  late final List<StreamSubscription<Object?>> _all;
  final _state = NormalizedGamepadState(), _held = <GamepadButton>{};
  int _way = 0;

  /// It has signs on its buttons instead of letters.
  bool signs = false;

  static const _iPhone = MethodChannel('dispatch/awake');

  /// Nobody touches the glass, so an iPhone would go dark in the middle of it.
  static void _awake(bool on) {
    if (defaultTargetPlatform == TargetPlatform.iOS) unawaited(_iPhone.invokeMethod<void>('keep', on).catchError((_) {}, test: (e) => e is MissingPluginException));
  }

  void dispose() {
    for (final s in _all) {
      unawaited(s.cancel());
    }
    _awake(false);
    // Not while the screen is being taken down.
    scheduleMicrotask(() => FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic);
  }

  void _gone() {
    if (!pressed.padded.value) return;
    _state
      ..axes.clear()
      ..buttons.clear();
    _held.clear();
    _way = 0;
    pressed
      ..pushPad(0)
      ..steer(0, 0)
      ..padded.value = false;
    onGone();
  }

  void _event(NormalizedGamepadEvent e) {
    _state.update(e);
    // Triggers come as a button, or as how far they are pulled.
    final now = {
      for (final b in GamepadButton.values) if (_state.isPressed(b)) b,
      if (_state.axisValue(GamepadAxis.leftTrigger) > 0.4) GamepadButton.leftTrigger,
      if (_state.axisValue(GamepadAxis.rightTrigger) > 0.4) GamepadButton.rightTrigger,
    };
    final fresh = now.difference(_held);
    _held
      ..clear()
      ..addAll(now);

    final stick = Offset(_state.axisValue(GamepadAxis.leftStickX), -_state.axisValue(GamepadAxis.leftStickY));
    var (way, angle) = stick.distance > 0.3 ? wayOf(stick) : (0, 0);
    for (final (button, bit) in const [(GamepadButton.dpadLeft, Press.left), (GamepadButton.dpadRight, Press.right), (GamepadButton.dpadUp, Press.up), (GamepadButton.dpadDown, Press.down)]) {
      if (now.contains(button)) way |= bit;
    }
    pressed
      ..steer(way, angle)
      ..pushPad([for (final b in buttons()) if (b.pad.buttons.any(now.contains)) b.bit].fold(0, (a, b) => a | b));

    final turned = way & ~_way;
    _way = way;
    // A stick that doesn't quite rest is nobody playing.
    if (fresh.isEmpty && way == 0) return;
    if (!pressed.padded.value) {
      signs = e.rawEvent.vendorId == 0x054c || const ['xmark.circle', 'circle.circle', 'square.circle', 'triangle.circle'].any(e.rawEvent.key.contains);
      FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
      pressed.padded.value = true;
    }
    if (fresh.contains(GamepadButton.start)) onMenu(PadMenu.pause);
    if (fresh.contains(GamepadButton.a)) onMenu(PadMenu.choose);
    if (fresh.contains(GamepadButton.b)) onMenu(PadMenu.back);
    if (turned & (Press.right | Press.down) != 0) onMenu(PadMenu.next);
    if (turned & (Press.left | Press.up) != 0) onMenu(PadMenu.previous);
  }
}

/// What the buttons of the controller do.
class PadLegend extends StatelessWidget {
  const PadLegend(this.all, {super.key, required this.signs});
  final List<ArenaButton> all;
  final bool signs;

  @override
  Widget build(BuildContext context) => Wrap(
        alignment: WrapAlignment.center,
        spacing: 16,
        runSpacing: 6,
        children: [
          for (final b in all)
            Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                Container(
                  width: 28,
                  height: 28,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.black45, border: Border.all(color: Colors.white, width: 2)),
                  child: signs && b.pad.sign != null
                      ? Icon(b.pad.sign, color: Colors.white, size: 15)
                      : Text(b.pad.letter, textScaler: TextScaler.noScaling, style: const TextStyle(color: Colors.white, fontSize: 14, height: 1, fontWeight: FontWeight.w900)),
                ),
                Text(b.label, style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w800, shadows: [Shadow(blurRadius: 6), Shadow(blurRadius: 2)])),
              ],
            ),
        ],
      );
}
