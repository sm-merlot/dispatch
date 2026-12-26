import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';
import '../words/tr.dart';

/// A spot on the map, as chats send it: a `geo:` address (RFC 5870) that is
/// all of a message.
class Place {
  const Place(this.latitude, this.longitude, {this.within, this.until, this.seen});
  final double latitude, longitude;

  /// How exact it is, in metres.
  final int? within;

  /// A live location: it changes until then, and this is when it last did, by
  /// the sender's clock.
  final DateTime? until, seen;

  Place live({required DateTime until, required DateTime seen}) => Place(latitude, longitude, within: within, until: until, seen: seen);

  double metresTo(Place other) => Geolocator.distanceBetween(latitude, longitude, other.latitude, other.longitude);

  static final _geo = RegExp(r'^geo:(-?\d{1,3}(?:\.\d+)?),(-?\d{1,3}(?:\.\d+)?)(?:,-?\d+(?:\.\d+)?)?((?:;[^;?\s]*)*)(?:\?\S*)?$', caseSensitive: false);
  static final _untilText = RegExp(r';until=(\d{9,11})(?=;|$)'), _seenText = RegExp(r';seen=(\d{9,11})(?=;|$)');
  static DateTime? _time(RegExp pattern, String text) => switch (pattern.firstMatch(text)?[1]) {
        null => null,
        final s => DateTime.fromMillisecondsSinceEpoch(int.parse(s) * 1000),
      };
  static final _u = RegExp(r';u=(\d{1,7})(?:\.\d+)?(?=;|$)', caseSensitive: false);

  static Place? parse(String text) {
    final m = _geo.firstMatch(text.trim());
    if (m == null) return null;
    final (lat, lon) = (double.parse(m[1]!), double.parse(m[2]!));
    if (lat.abs() > 90 || lon.abs() > 180) return null;
    return Place(lat, lon, within: int.tryParse(_u.firstMatch(m[3]!)?[1] ?? ''), until: _time(_untilText, m[3]!), seen: _time(_seenText, m[3]!));
  }

  /// Six decimals are a hand's breadth.
  String get _spot => '${latitude.toStringAsFixed(6)},${longitude.toStringAsFixed(6)}';
  String get message => 'geo:$_spot${within == null ? '' : ';u=$within'}'
      '${until == null ? '' : ';until=${until!.millisecondsSinceEpoch ~/ 1000}'}${seen == null ? '' : ';seen=${seen!.millisecondsSinceEpoch ~/ 1000}'}';
  String get words => '${latitude.toStringAsFixed(5)}, ${longitude.toStringAsFixed(5)}';

  /// "Within 15 m", when known.
  String? get exactness => switch (within) {
        null => null,
        final m when m < 1000 => tr('Within {0} m', [m]),
        final m => tr('Within {0} km', [(m / 1000).toStringAsFixed(m < 10000 ? 1 : 0)]),
      };

  /// Addresses that open it in a maps app, the best first.
  List<Uri> get maps => [
        if (defaultTargetPlatform == TargetPlatform.android)
          Uri.parse('geo:$_spot?q=$_spot')
        else
          Uri.https('maps.apple.com', '/', {'ll': _spot, 'q': _spot}),
        Uri.parse('https://www.openstreetmap.org/?mlat=${latitude.toStringAsFixed(6)}&mlon=${longitude.toStringAsFixed(6)}#map=17/${_spot.replaceFirst(',', '/')}'),
      ];

  Future<void> open() async {
    for (final uri in maps) {
      try {
        if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
      } on Exception {
        // No app for it: the next one.
      }
    }
  }
}

Place placeOf(Position p) => Place(p.latitude, p.longitude, within: p.accuracy > 0 ? p.accuracy.ceil() : null);

class LocationError implements Exception {
  const LocationError(this.message, {this.settings = false});
  final String message;

  /// Only the device's settings can help.
  final bool settings;
}

/// Finds this device. Throws [LocationError].
typedef Locator = Future<Place> Function();

final locatorProvider = Provider<Locator>((_) => () async {
      try {
        if (!await Geolocator.isLocationServiceEnabled()) {
          throw LocationError(tr('Location is turned off on this device.'));
        }
        var allowed = await Geolocator.checkPermission();
        if (allowed == LocationPermission.denied) allowed = await Geolocator.requestPermission();
        if (allowed == LocationPermission.deniedForever) {
          throw LocationError(tr('Dispatch may not see where you are. You can allow it in this device\'s settings.'), settings: true);
        }
        if (allowed == LocationPermission.denied) throw LocationError(tr('Dispatch may not see where you are.'));
        final p = await Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(accuracy: LocationAccuracy.best, timeLimit: Duration(seconds: 30)));
        return placeOf(p);
      } on LocationError {
        rethrow;
      } on TimeoutException {
        throw LocationError(tr('Can\'t find where you are. It works best outside or near a window.'));
      } on Exception {
        throw LocationError(tr('Can\'t find where you are.'));
      }
    });

final locationSettingsProvider = Provider<Future<bool> Function()>((_) => Geolocator.openAppSettings);
