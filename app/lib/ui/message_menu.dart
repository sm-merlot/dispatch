import 'dart:async';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import '../computer.dart';

/// Around what a link belongs to. Says which one is at a place on the screen.
class LinkArea extends StatelessWidget {
  const LinkArea(this.linkAt, {super.key, required this.child});
  final String? Function(Offset at) linkAt;
  final Widget child;

  @override
  Widget build(BuildContext context) => MetaData(metaData: this, child: child);
}

/// The text that can be selected in what [context] is of.
RenderEditable? editableIn(BuildContext context) {
  RenderEditable? text;
  void visit(RenderObject o) => o is RenderEditable ? text = o : o.visitChildren(visit);
  if (context.findRenderObject() case final o?) visit(o);
  return text;
}

/// Where in a message was pressed, and what is there.
typedef Pressed = ({Offset at, String? link, String? selected});

/// A long press of a finger, or a click with the right button, anywhere on
/// [child], whatever is in it.
class PressArea extends StatefulWidget {
  const PressArea({super.key, required this.onPressed, required this.child});
  final void Function(Pressed) onPressed;
  final Widget child;

  /// Whether the text at [context] is in one, which has a menu for it.
  static bool around(BuildContext context) => context.getInheritedWidgetOfExactType<_Around>() != null;

  @override
  State<PressArea> createState() => _PressAreaState();
}

class _PressAreaState extends State<PressArea> {
  Pressed? _right;

  /// The text that was pressed, and what was selected in it.
  RenderEditable? _text;
  TextSelection? _selection;

  Pressed _at(Offset at) {
    final hits = HitTestResult();
    WidgetsBinding.instance.hitTestInView(hits, at, View.of(context).viewId);
    String? link, selected;
    _text = null;
    for (final hit in hits.path) {
      switch (hit.target) {
        case RenderMetaData(metaData: LinkArea(:final linkAt)):
          link ??= linkAt(at);
        case final RenderEditable text:
          _text = text;
          _selection = text.selection;
          if (text.selection case final s? when s.isValid && !s.isCollapsed) {
            final here = text.globalToLocal(at);
            if (text.getBoxesForSelection(s).any((b) => b.toRect().contains(here))) selected ??= s.textInside(text.plainText);
          }
      }
    }
    return (at: at, link: link, selected: selected);
  }

  @override
  Widget build(BuildContext context) => Listener(
        // By the raw clicks: text that can be selected takes them for itself.
        // What is selected is read before the click changes it.
        onPointerDown: (e) => _right = e.kind == PointerDeviceKind.mouse && e.buttons == kSecondaryMouseButton ? _at(e.position) : null,
        onPointerUp: (e) {
          final right = _right;
          _right = null;
          if (right == null || (e.position - right.at).distance >= kTouchSlop) return;
          // After the text had it: on a Mac it selects a word, but the menu is
          // about the whole message.
          scheduleMicrotask(() {
            if (!mounted) return;
            final (text, was) = (_text, _selection);
            // The text itself has the new selection only with the next frame.
            if (text != null && text.attached) {
              final delegate = text.textSelectionDelegate;
              final now = delegate.textEditingValue;
              if (now.selection != was) {
                delegate.userUpdateTextEditingValue(
                    now.copyWith(selection: was ?? const TextSelection.collapsed(offset: 0)), SelectionChangedCause.tap);
              }
            }
            widget.onPressed(right);
          });
        },
        onPointerCancel: (_) => _right = null,
        child: RawGestureDetector(
          gestures: {
            LongPressGestureRecognizer: GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
              // Sooner than what is in it: the first one gets it.
              () => LongPressGestureRecognizer(
                duration: kLongPressTimeout - const Duration(milliseconds: 60),
                supportedDevices: const {PointerDeviceKind.touch, PointerDeviceKind.stylus},
              ),
              (press) => press.onLongPressStart = (d) {
                Feedback.forLongPress(context);
                widget.onPressed(_at(d.globalPosition));
              },
            ),
          },
          child: _Around(child: widget.child),
        ),
      );
}

class _Around extends InheritedWidget {
  const _Around({required super.child});

  @override
  bool updateShouldNotify(_Around old) => false;
}

/// To select a part of [text] with a finger.
void selectText(BuildContext context, String text) => showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: SizedBox(
            width: double.infinity,
            child: SelectableText(text, style: Theme.of(context).textTheme.bodyLarge),
          ),
        ),
      ),
    );

/// The toolbar of a text. Not for a right click where [PressArea] has a menu.
Widget textToolbar(BuildContext context, EditableTextState text) => onComputer && PressArea.around(context)
    ? const SizedBox.shrink()
    : AdaptiveTextSelectionToolbar.editableText(editableTextState: text);
