import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../location/location.dart';

/// A place in a chat. Tapping it opens a maps app.
class PlaceCard extends StatelessWidget {
  const PlaceCard(this.place, {super.key, required this.color});
  final Place place;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.bodySmall?.copyWith(color: color.withValues(alpha: 0.8));
    return Semantics(
      button: true,
      child: InkWell(
        onTap: place.open,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 10,
            children: [
              Icon(Icons.location_on, size: 34, color: Theme.of(context).colorScheme.primary),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Location', style: TextStyle(color: color, fontSize: 15, fontWeight: FontWeight.w600)),
                    Text([place.words, ?place.exactness].join('\n'), style: small),
                    Text('Open in maps', style: small?.copyWith(decoration: TextDecoration.underline)),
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

/// Finds where this device is and asks before it is sent. Null when it isn't
/// to be.
Future<Place?> pickLocation(BuildContext context, {required String to}) =>
    showModalBottomSheet<Place>(context: context, showDragHandle: true, isScrollControlled: true, builder: (_) => _Finder(to: to));

class _Finder extends ConsumerStatefulWidget {
  const _Finder({required this.to});
  final String to;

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
            Text('Send your location to ${widget.to}?', style: theme.textTheme.titleLarge),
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
                        (place == null ? 'Finding where you are…' : [?place.exactness, place.words].join('\n'))),
                  ),
                  if (place != null) TextButton(onPressed: place.open, child: const Text('Look on the map')),
                ],
              ),
            ),
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              spacing: 8,
              children: [
                TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
                if (error == null)
                  FilledButton(onPressed: place == null ? null : () => Navigator.of(context).pop(place), child: const Text('Send'))
                else ...[
                  if (error.settings)
                    TextButton(onPressed: () => ref.read(locationSettingsProvider)(), child: const Text('Settings')),
                  FilledButton(onPressed: _find, child: const Text('Try again')),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
