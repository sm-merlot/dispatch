import 'dart:convert';
import 'dart:ui' as ui;

import 'package:client/chat/previews.dart';
import 'package:client/ui/preview_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('the links in a text', () {
    expect(links('See https://a.org/x?y=1, (https://b.org/z) and https://c.org/w_(d)! http://e.org https://f https://'),
        ['https://a.org/x?y=1', 'https://b.org/z', 'https://c.org/w_(d)']);
  });

  test('what a page says of itself', () {
    final a = describe('''<html><head><title>Old</title><meta charset=utf-8>
      <META content='Cake &amp; "tea" &#127856;' property="og:title"><meta name="description" content="Two
      lines &lt;b&gt;"><meta property=og:image content=/cake.png></head>''');
    expect((a.title, a.words.contains('<b>'), a.picture), ('Cake & "tea" 🍰', true, '/cake.png'));
    expect(describe('<title lang="en"> Only this </title>'), (title: 'Only this', words: '', picture: null));
    expect(plain('&#0;&#xD800;&nope; &#x1F600;'), '&nope; 😀');
  });

  test('what others send is checked', () {
    String json(Object all) => jsonEncode(all);
    LinkPreview? read(String j) => LinkPreview.parse(j, body: 'https://www.a.org/x');
    expect(read(json({'url': 'https://www.a.org/x', 'title': 'A' * 500}))!.title.length, 201);
    expect(read(json({'url': 'https://www.a.org/x', 'title': 'A'}))!.site, 'a.org');
    for (final bad in ['', '[]', '{', json({'url': 'https://bank.org', 'title': 'A'}), json({'url': 'https://www.a.org/x', 'title': ' '}), json({'url': 'https://www.a.org/x', 'title': 'A', 'picture': '%'})]) {
      expect(read(bad), isNull, reason: bad);
    }
    expect(read(json({'url': 'https://www.a.org/x', 'title': 'A', 'picture': 'A' * 99999}))!.picture, isNull);
  });

  testWidgets('a page is looked at, and shown', (t) async {
    final asked = <String>[];
    late List<int> png;
    MockClient web() => MockClient((r) async {
          asked.add('${r.url}');
          return switch (r.url.path) {
            '/x' => http.Response.bytes(utf8.encode('<title>Käse</title><meta property="og:image" content="/p.png">'), 200, headers: {'content-type': 'text/html'}),
            '/p.png' => http.Response.bytes(png, 200, headers: {'content-type': 'image/png'}),
            '/file' => http.Response('x', 200, headers: {'content-type': 'application/pdf'}),
            _ => http.Response('', 404),
          };
        });
    final about = (await t.runAsync(() async {
      final drawing = ui.PictureRecorder();
      final canvas = ui.Canvas(drawing);
      for (var i = 0; i < 90; i++) {
        canvas.drawRect(Rect.fromLTWH(i * 10, 0, 10, 600), Paint()..color = Color(0xFF000000 + i * 654321 % 0xFFFFFF));
      }
      png = (await (await drawing.endRecording().toImage(900, 600)).toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
      expect(await fetchPreview('https://a.org/file', newClient: web), isNull);
      expect(await fetchPreview('https://a.org/none', newClient: web), isNull);
      return fetchPreview('https://a.org/x', newClient: web);
    }))!;
    expect((about.title, asked.last), ('Käse', 'https://a.org/p.png'));
    expect(about.picture!.length, inInclusiveRange(100, 24 << 10));
    expect(about.picture!.take(2), [0xFF, 0xD8]);
    // As it is after the way to the other side.
    final there = LinkPreview.parse(about.toJson(), body: 'https://a.org/x')!;
    expect(there.picture, about.picture);
    var removed = 0;
    for (final small in [true, false]) {
      await t.pumpWidget(MaterialApp(home: Scaffold(body: PreviewCard(there, color: Colors.black, small: small, onRemove: () => removed++))));
      expect(find.text('Käse'), findsOneWidget);
      expect(find.text('a.org'), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);
      await t.tap(find.byTooltip('Remove the preview'));
    }
    expect(removed, 2);
  });
}
