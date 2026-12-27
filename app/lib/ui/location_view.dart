import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../chat/state.dart';
import '../location/live.dart';
import '../location/location.dart';
import 'board_view.dart' show Notice;
import '../words/tr.dart';

/// Where this device is, once the user asked how far away someone is.
final herePlaceProvider = NotifierProvider<HerePlace, Place?>(HerePlace.new);

class HerePlace extends Notifier<Place?> {
  @override
  Place? build() => null;
  Future<void> find() async {
    final place = await ref.read(locatorProvider)();
    if (ref.mounted) state = place;
  }
}

/// A place in a chat. Tapping it shows it on a map.
class PlaceCard extends ConsumerStatefulWidget {
  const PlaceCard(this.place, {super.key, required this.color, required this.mine, required this.onTap});
  final Place place;
  final VoidCallback onTap;
  final Color color;
  final bool mine;

  @override
  ConsumerState<PlaceCard> createState() => _PlaceCardState();
}

class _PlaceCardState extends ConsumerState<PlaceCard> {
  Timer? _clock;
  bool _finding = false;

  bool get _live => widget.place.until?.isAfter(DateTime.now()) ?? false;

  @override
  void initState() {
    super.initState();
    _wind();
  }

  @override
  void didUpdateWidget(PlaceCard old) {
    super.didUpdateWidget(old);
    _wind();
  }

  /// "Moved 2 min ago" goes on by itself.
  void _wind() {
    if (!_live) {
      _clock?.cancel();
      _clock = null;
    } else {
      _clock ??= Timer.periodic(const Duration(seconds: 15), (_) {
        setState(() {});
        _wind();
      });
    }
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  Future<void> _measure() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _finding = true);
    try {
      await ref.read(herePlaceProvider.notifier).find();
    } on LocationError catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _finding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final (:place, :color, :mine) = (place: widget.place, color: widget.color, mine: widget.mine);
    final small = Theme.of(context).textTheme.bodySmall?.copyWith(color: color.withValues(alpha: 0.8));
    final live = _live;
    final here = ref.watch(herePlaceProvider);
    return Semantics(
      button: true,
      child: InkWell(
        onTap: widget.onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 10,
            children: [
              Icon(live ? Icons.share_location : Icons.location_on, size: 34, color: Theme.of(context).colorScheme.primary),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(live ? tr('Live location') : place.until != null ? tr('Live location ended') : tr('Location'),
                        style: TextStyle(color: color, fontSize: 15, fontWeight: FontWeight.w600)),
                    if (live && !mine && here != null)
                      Text(tr('{0} from you', [distance(here.metresTo(place))]), style: TextStyle(color: color, fontSize: 15)),
                    Text([
                      if (place.until == null) place.words,
                      ?place.exactness,
                      if (place.seen case final seen?) tr('Updated {0}', [ago(seen)]),
                      if (live) tr('Until {0}', [TimeOfDay.fromDateTime(place.until!).format(context)]),
                    ].join('\n'), style: small),
                    Text(tr('Show on map'), style: small?.copyWith(decoration: TextDecoration.underline)),
                    if (live && !mine)
                      TextButton(
                        onPressed: _finding ? null : _measure,
                        style: TextButton.styleFrom(padding: EdgeInsets.zero),
                        child: Text(_finding ? tr('Finding you…') : here == null ? tr('How far away?') : tr('Update distance')),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String ago(DateTime seen) {
  final d = DateTime.now().difference(seen);
  return d.inSeconds < 45 ? tr('just now') : d.inMinutes < 60 ? tr('{0} min ago', [max(1, d.inMinutes)]) : tr('{0} h ago', [d.inHours]);
}

/// As the crow flies.
String distance(double metres) => metres < 1000
    ? '${(metres / 10).round() * 10} m'
    : tr('{0} km', [(metres / 1000).toStringAsFixed(metres < 10000 ? 1 : 0)]);

/// As long as this device shares its live location, with a way to stop. For
/// one [chat], or for all.
class LiveNotice extends ConsumerWidget {
  const LiveNotice({super.key, this.chat});
  final String? chat;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shares = ref.watch(liveProvider);
    final account = ref.watch(addressProvider);
    final chats = [for (final MapEntry(key: c, value: s) in shares.entries) if (chat == null || c == chat && s.account == account) c];
    if (chats.isEmpty) return const SizedBox.shrink();
    final until = [for (final c in chats) shares[c]!.until].reduce((a, b) => a.isAfter(b) ? a : b);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      child: Notice(
        tr('Sharing your live location until {0}', [TimeOfDay.fromDateTime(until).format(context)]),
        action: TextButton(onPressed: () => chats.forEach(ref.read(liveProvider.notifier).stop), child: Text(tr('Stop'))),
      ),
    );
  }
}

/// Finds where this device is and asks before it is sent. Null when it isn't
/// to be.
/// With a time, it is to be shared live for that long, which [live] offers.
Future<({Place place, Duration? time})?> pickLocation(BuildContext context, {required String to, required bool live}) =>
    showModalBottomSheet(context: context, showDragHandle: true, isScrollControlled: true, builder: (_) => _Finder(to: to, live: live));

class _Finder extends ConsumerStatefulWidget {
  const _Finder({required this.to, required this.live});
  final String to;
  final bool live;

  @override
  ConsumerState<_Finder> createState() => _FinderState();
}

class _FinderState extends ConsumerState<_Finder> {
  Place? _place;
  LocationError? _error;

  @override
  void initState() {
    super.initState();
    _find();
  }

  Future<void> _find() async {
    setState(() {
      _place = null;
      _error = null;
    });
    try {
      final place = await ref.read(locatorProvider)();
      if (mounted) setState(() => _place = place);
    } on LocationError catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final (place, error) = (_place, _error);
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(tr('Send your location to {0}?', [widget.to]), style: theme.textTheme.titleLarge),
            const SizedBox(height: 16),
            Semantics(
              liveRegion: true,
              child: Row(
                spacing: 12,
                children: [
                  if (error != null)
                    const Icon(Icons.location_off_outlined)
                  else if (place != null)
                    Icon(Icons.location_on, color: theme.colorScheme.primary)
                  else
                    const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2)),
                  Expanded(
                    child: Text(error?.message ??
                        (place == null ? tr('Finding your location…') : [?place.exactness, place.words].join('\n'))),
                  ),
                  if (place != null) TextButton(onPressed: place.open, child: Text(tr('Show on map'))),
                ],
              ),
            ),
            const SizedBox(height: 20),
            OverflowBar(
              alignment: MainAxisAlignment.end,
              overflowAlignment: OverflowBarAlignment.end,
              spacing: 8,
              overflowSpacing: 8,
              children: [
                TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Cancel'))),
                if (error == null) ...[
                  if (widget.live)
                    MenuAnchor(
                      menuChildren: [
                        for (final (words, time) in [
                          (tr('For 15 minutes'), Duration(minutes: 15)),
                          (tr('For 1 hour'), Duration(hours: 1)),
                          (tr('For 8 hours'), Duration(hours: 8)),
                        ])
                          MenuItemButton(
                            onPressed: () => Navigator.of(context).pop((place: place!, time: time)),
                            child: Text(words),
                          ),
                      ],
                      builder: (_, menu, _) => OutlinedButton.icon(
                        onPressed: place == null ? null : () => menu.isOpen ? menu.close() : menu.open(),
                        icon: const Icon(Icons.share_location, size: 18),
                        label: Text(tr('Share live location')),
                      ),
                    ),
                  FilledButton(
                    onPressed: place == null ? null : () => Navigator.of(context).pop((place: place, time: null)),
                    child: Text(tr('Send')),
                  ),
                ]
                else ...[
                  if (error.settings)
                    TextButton(onPressed: () => ref.read(locationSettingsProvider)(), child: Text(tr('Settings'))),
                  FilledButton(onPressed: _find, child: Text(tr('Try again'))),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
