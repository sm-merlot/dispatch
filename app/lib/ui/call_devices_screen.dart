import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../calls/media.dart';
import '../calls/preview.dart';
import '../words/tr.dart';

/// What to hear, speak and film with in the next call. For computers: a phone
/// uses what is connected to it when the call comes.
class CallDevicesScreen extends ConsumerStatefulWidget {
  const CallDevicesScreen({super.key});

  @override
  ConsumerState<CallDevicesScreen> createState() => _CallDevicesScreenState();
}

class _CallDevicesScreenState extends ConsumerState<CallDevicesScreen> {
  late final CallDevices _devices = ref.read(callDevicesProvider);
  List<CallDevice>? _all;

  /// They are only on when that is asked for.
  bool _filming = false, _listening = false;

  @override
  void initState() {
    super.initState();
    _devices.onChange(() => unawaited(_look()));
    unawaited(_look());
  }

  @override
  void dispose() {
    _devices.onChange(null);
    super.dispose();
  }

  Future<void> _look() async {
    var all = const <CallDevice>[];
    try {
      all = await _devices.all();
    } catch (_) {
      // Said below.
    }
    if (mounted) setState(() => _all = all);
  }

  Future<void> _ring(CallDevice output) async {
    final messenger = ScaffoldMessenger.of(context);
    if (await _devices.ring(output) || !messenger.mounted) return;
    messenger.showSnackBar(SnackBar(content: Text(tr('{0} can\'t be used.', [output.label]))));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final kept = ref.watch(keptDevicesProvider);
    final all = _all;
    CallDevice? used(DeviceKind kind) {
      final some = all!.where((d) => d.kind == kind);
      return some.where((d) => d.id == kept[kind]).firstOrNull ?? some.firstOrNull;
    }

    Widget part(DeviceKind kind, String name, IconData icon) {
      final some = [for (final d in all!) if (d.kind == kind) d];
      return RadioGroup<String>(
        groupValue: used(kind)?.id,
        onChanged: (id) {
          final device = some.where((d) => d.id == id).firstOrNull;
          if (device != null) unawaited(ref.read(keptDevicesProvider.notifier).keep(device));
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Semantics(
                header: true,
                child: Text(name, style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary)),
              ),
            ),
            if (some.isEmpty) ListTile(title: Text(tr('None found'))),
            for (final d in some) RadioListTile<String>(value: d.id, title: Text(d.label), secondary: Icon(icon)),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: Text(tr('Calls'))),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: all == null
                ? const Center(child: CircularProgressIndicator())
                : ListView(
                    children: [
                      Padding(
                        padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
                        child: Text(tr('For the next call. One that isn\'t connected then is left out, and used again when it is back.')),
                      ),
                      part(DeviceKind.output, tr('Sound'), Icons.volume_up_outlined),
                      if (used(DeviceKind.output) case final output?) _Try(tr('Play a sound'), Icons.play_arrow, () => _ring(output)),
                      part(DeviceKind.microphone, tr('Microphone'), Icons.mic_none),
                      if (used(DeviceKind.microphone) case final microphone?)
                        _listening
                            ? _Level(key: ValueKey(microphone.id), _devices, microphone)
                            : _Try(tr('Try the microphone'), Icons.mic_none, () => setState(() => _listening = true)),
                      part(DeviceKind.camera, tr('Camera'), Icons.videocam_outlined),
                      if (all.any((d) => d.kind == DeviceKind.camera))
                        _filming
                            ? Padding(
                                padding: const EdgeInsets.all(16),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: AspectRatio(
                                    aspectRatio: 16 / 9,
                                    child: ColoredBox(color: Colors.black, child: _devices.preview(used(DeviceKind.camera)?.id)),
                                  ),
                                ),
                              )
                            : _Try(tr('Try the camera'), Icons.videocam_outlined, () => setState(() => _filming = true)),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class _Try extends StatelessWidget {
  const _Try(this.label, this.icon, this.onPressed);
  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Align(
        alignment: AlignmentDirectional.centerStart,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: OutlinedButton.icon(onPressed: onPressed, icon: Icon(icon), label: Text(label)),
        ),
      );
}

/// A bar that moves while somebody speaks.
class _Level extends StatefulWidget {
  const _Level(this.devices, this.microphone, {super.key});
  final CallDevices devices;
  final CallDevice microphone;

  @override
  State<_Level> createState() => _LevelState();
}

class _LevelState extends State<_Level> {
  late final Stream<double> _level = widget.devices.level(widget.microphone);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(16),
        child: StreamBuilder<double>(
          stream: _level,
          builder: (_, now) => now.hasError
              ? Text(tr('The microphone can\'t be used. Dispatch may need to be allowed to in the device\'s settings.'))
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 8,
                  children: [
                    Text(tr('Say something:')),
                    // Speech is far from the loudest there is.
                    LinearProgressIndicator(
                      value: sqrt((now.data ?? 0) * 4).clamp(0, 1).toDouble(),
                      minHeight: 8,
                      borderRadius: BorderRadius.circular(4),
                      semanticsLabel: tr('How loud it is'),
                    ),
                  ],
                ),
        ),
      );
}
