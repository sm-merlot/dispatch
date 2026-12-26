import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../chat/state.dart';
import '../words/tr.dart';

/// One from GIPHY. Its rules (developers.giphy.com/docs/api): asked by the app
/// itself, not through a server of ours; addresses used as they come; nothing
/// kept, left out or put in another order; and its name where it is used.
class Gif {
  const Gif({required this.url, required this.small, required this.shape, required this.title});

  /// What is sent.
  final String url;

  /// To choose from.
  final String small;

  /// Its width by its height.
  final double shape;
  final String title;

  static Gif? fromJson(Object? json) {
    if (json case {'images': final Map images}) {
      String? url(String name, String kind) => switch (images[name]) { final Map i => i[kind] as String?, _ => null };
      final sent = url('downsized', 'url') ?? url('original', 'url');
      if (sent == null || sent.isEmpty) return null;
      final (w, h) = switch (images['fixed_height']) {
        {'width': final w, 'height': final h} => (double.tryParse('$w') ?? 1, double.tryParse('$h') ?? 1),
        _ => (1.0, 1.0),
      };
      return Gif(
        url: sent,
        small: url('fixed_height', 'webp') ?? url('fixed_height', 'url') ?? sent,
        shape: w > 0 && h > 0 ? (w / h).clamp(0.4, 3.0) : 1,
        title: switch (json['title']) { final String t when t.trim().isNotEmpty => t.trim(), _ => 'GIF' },
      );
    }
    return null;
  }

  static final _host = RegExp(r'^(media\d*|i)\.giphy\.com$');

  /// The address, when a message is nothing but one of these.
  static String? parse(String text) {
    final url = text.trim();
    if (!url.startsWith('https://') || url.contains(RegExp(r'\s'))) return null;
    final uri = Uri.tryParse(url);
    return uri != null && _host.hasMatch(uri.host) && uri.path.endsWith('.gif') ? url : null;
  }
}

class GifError implements Exception {
  const GifError(this.message);
  final String message;
}

/// The user's own key for GIPHY, for who has no server that gives one.
class OwnGifKey extends AsyncNotifier<String> {
  static const _kept = 'giphy_key';

  @override
  Future<String> build() async => (await SharedPreferences.getInstance()).getString(_kept) ?? '';

  Future<void> set(String key) async {
    final prefs = await SharedPreferences.getInstance();
    await (key.isEmpty ? prefs.remove(_kept) : prefs.setString(_kept, key));
    state = AsyncData(key);
  }
}

final ownGifKeyProvider = AsyncNotifierProvider<OwnGifKey, String>(OwnGifKey.new);

/// Asked for again each time it is needed, until there is one.
final serverGifKeyProvider = FutureProvider.autoDispose<String?>((ref) async => ref.watch(chatProvider)?.gifKey());

/// Empty without one: then there are no GIFs to choose from.
final gifKeyProvider = Provider.autoDispose<String>((ref) => switch (ref.watch(ownGifKeyProvider).value) {
      final own? when own.isNotEmpty => own,
      _ => ref.watch(serverGifKeyProvider).value ?? '',
    });

final gifClientProvider = Provider<http.Client Function()>((_) => http.Client.new);

/// What is found for some words, or without any what is trending. Each page is
/// one of the 100 requests an hour that all on a platform share.
class GifList extends AsyncNotifier<List<Gif>> {
  GifList(this.words);
  final String words;
  static const _page = 30;

  bool _all = false, _asking = false;
  int _next = 0;

  @override
  Future<List<Gif>> build() {
    _all = false;
    _next = 0;
    return _ask();
  }

  /// The next page. One that fails is asked for again by scrolling on.
  Future<void> more() async {
    final before = state.value;
    if (before == null || _all || _asking) return;
    _asking = true;
    try {
      final next = await _ask();
      if (ref.mounted) state = AsyncData([...before, ...next]);
    } on GifError {
      // Those that are there stay.
    } finally {
      _asking = false;
    }
  }

  Future<List<Gif>> _ask() async {
    final web = ref.read(gifClientProvider)();
    try {
      final answer = await web
          .get(Uri.https('api.giphy.com', words.isEmpty ? '/v1/gifs/trending' : '/v1/gifs/search', {
            'api_key': ref.read(gifKeyProvider),
            // No more is taken.
            if (words.isNotEmpty) 'q': String.fromCharCodes(words.runes.take(50)),
            'limit': '$_page',
            'offset': '$_next',
            'rating': 'pg-13',
          }))
          .timeout(const Duration(seconds: 15));
      if (answer.statusCode == 429) throw GifError(tr('That was all GIPHY gives us for this hour. Try again later.'));
      if (answer.statusCode != 200) throw GifError(tr('GIPHY doesn\'t answer as it should.'));
      if (jsonDecode(utf8.decode(answer.bodyBytes)) case {'data': final List data}) {
        _next += data.length;
        _all = data.length < _page;
        return [for (final d in data) ?Gif.fromJson(d)];
      }
      throw GifError(tr('GIPHY doesn\'t answer as it should.'));
    } on GifError {
      rethrow;
    } on FormatException {
      throw GifError(tr('GIPHY doesn\'t answer as it should.'));
    } on Exception catch (e) {
      if (e is! IOException && e is! http.ClientException && e is! TimeoutException) rethrow;
      throw GifError(tr('Can\'t reach GIPHY.'));
    } finally {
      web.close();
    }
  }
}

final gifsProvider = AsyncNotifierProvider.autoDispose.family<GifList, List<Gif>, String>(GifList.new, retry: (_, _) => null);
