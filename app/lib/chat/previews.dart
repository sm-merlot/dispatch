import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show compute, visibleForTesting;
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;

/// What a page says about itself, shown under a link to it. Whoever sends the
/// link looks at the page and sends this along, encrypted: those who read it
/// don't show themselves to the site.
class LinkPreview {
  const LinkPreview({required this.url, required this.title, this.words = '', this.picture});

  /// As it is written in the message.
  final String url;
  final String title;
  final String words;

  /// A small JPEG.
  final Uint8List? picture;

  /// Where the link goes. Not what the page or the sender says about that.
  String get site => (Uri.tryParse(url)?.host ?? '').replaceFirst(RegExp(r'^www\.'), '');

  static const _mostTitle = 200, _mostWords = 300, _mostPicture = 24 << 10;

  String toJson() => jsonEncode({
        'url': url,
        'title': title,
        if (words.isNotEmpty) 'words': words,
        if (picture case final picture?) 'picture': base64Encode(picture),
      });

  /// Null when it is none, or not about a link in [body].
  static LinkPreview? parse(String? json, {required String body}) {
    if (json == null) return null;
    try {
      if (jsonDecode(json) case {'url': final String url, 'title': final String title} && final Map<String, Object?> all
          when title.trim().isNotEmpty && links(body).contains(url)) {
        final picture = switch (all['picture']) { final String p when p.length < 3 * _mostPicture => base64Decode(p), _ => null };
        return LinkPreview(url: url, title: _cut(title, _mostTitle), words: _cut('${all['words'] ?? ''}', _mostWords), picture: picture);
      }
    } on FormatException {
      // Something else.
    }
    return null;
  }
}

String _cut(String s, int most) {
  final line = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  return line.length <= most ? line : '${line.substring(0, most).trimRight()}…';
}

final _link = RegExp(r'''https://[^\s<>"'`]+''');

/// The web addresses in a text, without what ends the sentence.
Iterable<String> links(String text) => [
      for (final m in _link.allMatches(text))
        if (_trimmed(m[0]!) case final url when Uri.tryParse(url)?.host.contains('.') ?? false) url,
    ];

String _trimmed(String url) {
  while (true) {
    final last = url[url.length - 1];
    if (!'.,;:!?*_~'.contains(last) && !(last == ')' && !url.contains('('))) return url;
    url = url.substring(0, url.length - 1);
  }
}

/// How much of a page is read: what it says about itself is at its start.
const _mostPage = 768 << 10;
const _mostFile = 6 << 20;

/// Looks at a page. Null when it can't be reached or says nothing.
Future<LinkPreview?> fetchPreview(String url, {http.Client Function() newClient = http.Client.new}) async {
  final web = newClient();
  try {
    return await _fetch(url, web).timeout(const Duration(seconds: 12));
  } catch (_) {
    return null;
  } finally {
    web.close();
  }
}

Future<LinkPreview?> _fetch(String url, http.Client web) async {
  final page = await _get(web, Uri.parse(url), _mostPage, 'text/html,application/xhtml+xml', cut: true);
  if (page == null || !page.type.contains('html')) return null;
  final html = page.type.contains('8859-1') || page.type.contains('1252') ? latin1.decode(page.bytes) : utf8.decode(page.bytes, allowMalformed: true);
  final about = describe(html);
  if (about.title.isEmpty) return null;
  Uint8List? picture;
  if (about.picture case final from?) {
    try {
      final at = page.at.resolve(from);
      final file = at.isScheme('https') ? await _get(web, at, _mostFile, 'image/*') : null;
      if (file != null) picture = await _small(file.bytes);
    } catch (_) {
      // Without it, then.
    }
  }
  return LinkPreview(url: url, title: _cut(about.title, LinkPreview._mostTitle), words: _cut(about.words, LinkPreview._mostWords), picture: picture);
}

/// With [cut] the start is enough of what is too long.
Future<({Uint8List bytes, String type, Uri at})?> _get(http.Client web, Uri from, int most, String accept, {bool cut = false}) async {
  final request = http.Request('GET', from)
    ..headers.addAll({'accept': accept, 'user-agent': 'Mozilla/5.0 (compatible; LinkPreview/1.0)'});
  final answer = await web.send(request);
  if (answer.statusCode != 200) return null;
  final bytes = BytesBuilder(copy: false);
  await for (final part in answer.stream) {
    bytes.add(part);
    if (bytes.length > most) {
      if (!cut) return null;
      break;
    }
  }
  final at = switch (answer) { http.BaseResponseWithUrl(:final url) => url, _ => from };
  return (bytes: bytes.takeBytes(), type: (answer.headers['content-type'] ?? '').toLowerCase(), at: at);
}

final _meta = RegExp(r'<meta\s[^>]*>', caseSensitive: false);
final _attribute = RegExp(r'''([\w:-]+)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+))''');
final _title = RegExp(r'<title[^>]*>([^<]*)', caseSensitive: false);

/// What a page's head says of it, for others to show.
({String title, String words, String? picture}) describe(String html) {
  final said = <String, String>{};
  for (final tag in _meta.allMatches(html)) {
    final all = {for (final a in _attribute.allMatches(tag[0]!)) a[1]!.toLowerCase(): a[2] ?? a[3] ?? a[4] ?? ''};
    final name = (all['property'] ?? all['name'])?.toLowerCase(), content = plain(all['content'] ?? '');
    if (name != null && content.isNotEmpty) said.putIfAbsent(name, () => content);
  }
  return (
    title: said['og:title'] ?? said['twitter:title'] ?? plain(_title.firstMatch(html)?[1] ?? ''),
    words: said['og:description'] ?? said['twitter:description'] ?? said['description'] ?? '',
    picture: said['og:image:secure_url'] ?? said['og:image'] ?? said['twitter:image'],
  );
}

const _named = {'amp': '&', 'lt': '<', 'gt': '>', 'quot': '"', 'apos': "'", 'nbsp': ' ', 'ndash': '–', 'mdash': '—', 'hellip': '…', 'rsquo': '’', 'lsquo': '‘', 'rdquo': '”', 'ldquo': '“', 'middot': '·'};

/// The text that is meant in HTML.
@visibleForTesting
String plain(String html) => html.replaceAllMapped(RegExp(r'&(?:#(\d{1,7})|#[xX]([0-9a-fA-F]{1,6})|(\w+));'), (m) {
      final code = m[1] != null ? int.parse(m[1]!) : m[2] != null ? int.parse(m[2]!, radix: 16) : null;
      if (code != null) return code > 0 && code <= 0x10ffff && (code < 0xd800 || code > 0xdfff) ? String.fromCharCode(code) : '';
      return _named[m[3]] ?? m[0]!;
    }).trim();

/// As a JPEG that fits in a message. Null for one too small to look at.
Future<Uint8List?> _small(Uint8List bytes) async {
  const wide = 480;
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  final codec = await ui.instantiateImageCodecWithSize(buffer, getTargetSize: (w, h) => ui.TargetImageSize(width: min(w, wide)));
  final image = (await codec.getNextFrame()).image;
  codec.dispose();
  if (image.width < 120 || image.height < 60) {
    image.dispose();
    return null;
  }
  // A JPEG sees through nothing.
  final recorder = ui.PictureRecorder();
  final height = min(image.height, image.width * 5 ~/ 4);
  ui.Canvas(recorder)
    ..drawColor(const ui.Color(0xFFFFFFFF), ui.BlendMode.src)
    ..drawImage(image, ui.Offset.zero, ui.Paint());
  final drawing = recorder.endRecording();
  final flat = await drawing.toImage(image.width, height);
  try {
    final raw = (await flat.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    return await compute(_jpeg, (raw.buffer.asUint8List(), flat.width, flat.height));
  } finally {
    image.dispose();
    drawing.dispose();
    flat.dispose();
  }
}

Uint8List? _jpeg((Uint8List, int, int) raw) {
  final image = img.Image.fromBytes(width: raw.$2, height: raw.$3, bytes: raw.$1.buffer, numChannels: 4);
  for (final (width, quality) in [(raw.$2, 72), (raw.$2, 50), (raw.$2 * 2 ~/ 3, 50), (raw.$2 ~/ 2, 40)]) {
    final small = width == raw.$2 ? image : img.copyResize(image, width: width, interpolation: img.Interpolation.average);
    final done = img.encodeJpg(small, quality: quality);
    if (done.length <= LinkPreview._mostPicture) return done;
  }
  return null;
}
