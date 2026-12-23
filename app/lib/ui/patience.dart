import 'dart:async';

import 'package:flutter/widgets.dart';

/// Shows [child] only once something has been [wrong] for a while. When the app
/// opens or comes back, the first tries often fail before there is a network.
class Patience extends StatefulWidget {
  const Patience({super.key, required this.wrong, required this.child});
  final bool wrong;
  final Widget child;

  /// Long enough for a few tries.
  static const time = Duration(seconds: 10);

  @override
  State<Patience> createState() => _PatienceState();
}

class _PatienceState extends State<Patience> {
  Timer? _timer;
  bool _over = false;
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onResume: () => setState(_restart));
    _restart();
  }

  @override
  void didUpdateWidget(Patience old) {
    super.didUpdateWidget(old);
    if (old.wrong != widget.wrong) _restart();
  }

  @override
  void dispose() {
    _life.dispose();
    _timer?.cancel();
    super.dispose();
  }

  void _restart() {
    _timer?.cancel();
    _over = false;
    _timer = widget.wrong ? Timer(Patience.time, () => setState(() => _over = true)) : null;
  }

  @override
  Widget build(BuildContext context) => widget.wrong && _over ? widget.child : const SizedBox.shrink();
}
