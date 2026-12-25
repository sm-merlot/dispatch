import 'package:client/gifs/gifs.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a message that is nothing but a GIF', () {
    const url = 'https://media3.giphy.com/media/v1.abc/x/giphy-downsized.gif?cid=1&ep=v1&ct=g';
    expect(Gif.parse(' $url\n'), url);
    for (final other in [
      'Look: $url',
      '$url $url',
      'http://media3.giphy.com/x/giphy.gif',
      'https://media3.giphy.com.example.org/x/giphy.gif',
      'https://example.org/media3.giphy.com/giphy.gif',
      'https://giphy.com/gifs/x',
      '',
    ]) {
      expect(Gif.parse(other), isNull, reason: other);
    }
  });

  test('what GIPHY says of one', () {
    final gif = Gif.fromJson({
      'title': '',
      'images': {
        'original': {'url': 'https://media1.giphy.com/o.gif'},
        'fixed_height': {'url': 'https://media1.giphy.com/200.gif', 'width': '300', 'height': '200'},
      },
    })!;
    expect((gif.url, gif.small, gif.shape, gif.title), ('https://media1.giphy.com/o.gif', 'https://media1.giphy.com/200.gif', 1.5, 'GIF'));
    expect(Gif.fromJson({'images': <String, Object>{}}), isNull);
    expect(Gif.fromJson('x'), isNull);
  });
}
