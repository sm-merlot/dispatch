import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../chat/client.dart';
import '../chat/store.dart';
import '../location/location.dart';
import '../xmpp/map_server.dart';
import 'group_screen.dart' show nameOf;
import 'location_view.dart';
import 'session_icon.dart';
import '../words/tr.dart';

/// Loads the pieces of the map, and keeps them on this device.
final tilesProvider = Provider<TileProvider Function(MapServer)>((_) => (server) => NetworkTileProvider(
      headers: {'Authorization': server.authorization},
      silenceExceptions: true,
      cachingProvider: BuiltInMapCachingProvider.getOrCreateInstance(maxCacheSize: 200 * 1000 * 1000),
    ));

/// Shows a place of a chat on a map, or in a maps app when there is no server
/// for one.
Future<void> openPlace(BuildContext context, ChatClient client, String chat, ChatMessage message, Place place) async {
  final server = await client.mapServer();
  if (server == null || !context.mounted) return place.open();
  await Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => MapScreen(client: client, chat: chat, message: message, place: place, server: server),
  ));
}

typedef _Spot = ({String who, Place place});

/// A place on a map, together with everybody who shares theirs live in that
/// chat. They move.
class MapScreen extends ConsumerStatefulWidget {
  const MapScreen({super.key, required this.client, required this.chat, required this.message, required this.place, required this.server});
  final ChatClient client;
  final String chat;
  final ChatMessage message;
  final Place place;
  final MapServer server;

  @override
  ConsumerState<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends ConsumerState<MapScreen> {
  final _map = MapController();
  late final TileProvider _tiles = ref.read(tilesProvider)(widget.server);
  late final Timer _clock;
  late List<_Spot> _spots;

  /// Whom the map follows. Null once the user moved it.
  late String? _follow = _who(widget.message);
  late String _chosen = _who(widget.message);
  bool _finding = false;

  String _who(ChatMessage m) => m.mine ? widget.client.account : m.sender ?? widget.chat;

  @override
  void initState() {
    super.initState();
    _spots = _look();
    widget.client.addListener(_changed);
    // "2 min ago" goes on, and shares end.
    _clock = Timer.periodic(const Duration(seconds: 15), (_) => _changed());
  }

  @override
  void dispose() {
    widget.client.removeListener(_changed);
    _clock.cancel();
    _map.dispose();
    super.dispose();
  }

  /// The one that was opened first.
  List<_Spot> _look() {
    final now = DateTime.now();
    final opened = _who(widget.message);
    final live = <String, Place>{};
    Place? same;
    for (final m in widget.client.store.messages(widget.chat, limit: 300)) {
      if (m.retracted) continue;
      final place = Place.parse(m.body);
      if (place == null) continue;
      if (m.id == widget.message.id && m.mine == widget.message.mine) same = place;
      // The newest message is the first.
      if (place.until?.isAfter(now) ?? false) live.putIfAbsent(_who(m), () => place);
    }
    final place = same ?? widget.place;
    // One that is over stays where it was.
    final first = place.until?.isAfter(now) ?? false ? live[opened] ?? place : place;
    return [
      (who: opened, place: first),
      for (final MapEntry(:key, :value) in live.entries) if (key != opened) (who: key, place: value),
    ];
  }

  void _changed() {
    if (!mounted) return;
    setState(() => _spots = _look());
    if (_follow != null) _center(_follow!);
  }

  static LatLng _at(Place p) => LatLng(p.latitude, p.longitude);
  Place? _of(String who) => _spots.where((s) => s.who == who).firstOrNull?.place;

  void _center(String who) {
    final place = _of(who);
    if (place != null) _map.move(_at(place), _map.camera.zoom);
  }

  void _choose(String who) {
    setState(() => _chosen = _follow = who);
    _center(who);
  }

  Future<void> _here() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _finding = true);
    try {
      await ref.read(herePlaceProvider.notifier).find();
      final here = ref.read(herePlaceProvider), there = _of(_chosen);
      if (!mounted || here == null || there == null) return;
      _follow = null;
      _map.fitCamera(CameraFit.coordinates(
          coordinates: [_at(here), _at(there)], padding: const EdgeInsets.fromLTRB(60, 80, 60, 60), maxZoom: 17));
    } on LocationError catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _finding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final here = ref.watch(herePlaceProvider);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final chosen = _of(_chosen) == null ? _spots.first : (who: _chosen, place: _of(_chosen)!);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Map'))),
      body: Column(
        children: [
          Expanded(
            child: FlutterMap(
              mapController: _map,
              options: MapOptions(
                initialCenter: _at(_spots.first.place),
                initialZoom: 15,
                minZoom: 2,
                maxZoom: 19,
                backgroundColor: scheme.surfaceContainerHighest,
                interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
                onPositionChanged: (_, byHand) {
                  if (byHand && _follow != null) setState(() => _follow = null);
                },
              ),
              children: [
                TileLayer(
                  urlTemplate: widget.server.tiles,
                  maxNativeZoom: 19,
                  tileProvider: _tiles,
                  tileBuilder: dark ? darkModeTileBuilder : null,
                ),
                CircleLayer(circles: [
                  for (final (:who, :place) in _spots)
                    if (place.within case final within? when within < 2000)
                      CircleMarker(
                        point: _at(place),
                        radius: within.toDouble(),
                        useRadiusInMeter: true,
                        color: scheme.primary.withValues(alpha: who == chosen.who ? 0.16 : 0.08),
                      ),
                ]),
                if (here != null)
                  MarkerLayer(markers: [
                    Marker(
                      point: _at(here),
                      width: 20,
                      height: 20,
                      child: Semantics(
                        label: tr('You are here'),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Colors.blue,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 3),
                            boxShadow: kElevationToShadow[2],
                          ),
                        ),
                      ),
                    ),
                  ]),
                // The chosen one on top.
                for (final spot in [..._spots.where((s) => s.who != chosen.who), chosen])
                  TweenAnimationBuilder<LatLng>(
                    key: ValueKey(spot.who),
                    tween: _Way(end: _at(spot.place)),
                    duration: const Duration(milliseconds: 900),
                    curve: Curves.easeInOut,
                    builder: (_, at, child) => MarkerLayer(markers: [Marker(point: at, width: 52, height: 52, child: child!)]),
                    child: GestureDetector(onTap: () => _choose(spot.who), child: _face(spot.who, spot.who == chosen.who)),
                  ),
                Align(
                  alignment: Alignment.topRight,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 8,
                      children: [
                        FloatingActionButton.small(
                          heroTag: null,
                          tooltip: tr('My location'),
                          onPressed: _finding ? null : _here,
                          child: _finding
                              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                              : const Icon(Icons.my_location),
                        ),
                        if (_follow == null)
                          FloatingActionButton.small(
                            heroTag: null,
                            tooltip: tr('Follow {0}', [_name(chosen.who)]),
                            onPressed: () => _choose(chosen.who),
                            child: const Icon(Icons.filter_center_focus),
                          ),
                      ],
                    ),
                  ),
                ),
                // Always to be seen: that is OpenStreetMap's condition.
                Align(
                  alignment: Alignment.bottomRight,
                  child: Material(
                    color: scheme.surface.withValues(alpha: 0.8),
                    child: InkWell(
                      onTap: () => launchUrl(Uri.parse('https://www.openstreetmap.org/copyright'), mode: LaunchMode.externalApplication),
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                        child: Text(tr('© OpenStreetMap contributors'), style: TextStyle(fontSize: 11)),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          SafeArea(top: false, child: _about(chosen, here)),
        ],
      ),
    );
  }

  String _name(String who) => nameOf(widget.client, who);

  Widget _face(String who, bool chosen) => Semantics(
        label: _name(who),
        button: true,
        child: Container(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: chosen ? Theme.of(context).colorScheme.primary : Colors.white, width: 3),
            color: Colors.white,
            boxShadow: kElevationToShadow[3],
          ),
          child: FittedBox(
            child: PersonIcon(
              widget.client.person(who) ?? Contact(address: who, name: _name(who), accepted: true),
              client: widget.client,
            ),
          ),
        ),
      );

  Widget _about(_Spot spot, Place? here) {
    final live = spot.place.until?.isAfter(DateTime.now()) ?? false;
    return ListTile(
      leading: Icon(live ? Icons.share_location : Icons.location_on, color: Theme.of(context).colorScheme.primary),
      title: Text(_name(spot.who)),
      subtitle: Text([
        if (live) tr('Live until {0}', [TimeOfDay.fromDateTime(spot.place.until!).format(context)]) else if (spot.place.until != null) tr('Live location ended'),
        if (spot.place.seen case final seen?) tr('Updated {0}', [ago(seen)]),
        if (here != null && spot.who != widget.client.account) tr('{0} from you', [distance(here.metresTo(spot.place))]),
      ].join(' · ')),
      trailing: TextButton(onPressed: spot.place.open, child: Text(tr('Open in maps'))),
    );
  }
}

/// From one spot to the next. The short way round the world.
class _Way extends Tween<LatLng> {
  _Way({super.end});

  @override
  LatLng lerp(double t) {
    final (a, b) = (begin!, end!);
    if ((b.longitude - a.longitude).abs() > 180) return b;
    return LatLng(a.latitude + (b.latitude - a.latitude) * t, a.longitude + (b.longitude - a.longitude) * t);
  }
}
