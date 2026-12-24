import 'package:client/ui/marks.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  String agent(String s) => bitsOf(s, agent: true).join(' ¦ ');
  String person(String s) => bitsOf(s, agent: false).join(' ¦ ');

  test('Markdown, from agents and people', () {
    for (final f in [agent, person]) {
      expect(f('It is **done** now'), 'It is  ¦ done|bold ¦  now');
      expect(f('~~old~~ new'), 'old|struck ¦  new');
      expect(f('## What changed'), 'What changed|bold|h2');
      expect(f('- one\n  * two\n- [ ] three\n- [x] four'), '•  ¦ one ¦ \n ¦   •  ¦ two ¦ \n ¦ ☐  ¦ three ¦ \n ¦ ☑  ¦ four');
      expect(f('> said'), '▎ |quiet ¦ said|quiet');
      expect(f('run `a **b**`'), 'run  ¦ a **b**|code');
      expect(f('**see `x`**'), 'see |bold ¦ x|bold|code');
      expect(f('[the PR](https://a.example/1)'), 'the PR|https://a.example/1');
      expect(f('at https://a.example/x_y_z.'), 'at  ¦ https://a.example/x_y_z|https://a.example/x_y_z ¦ .');
    }
  });

  test('one star or underscore is a mark for people only', () {
    expect(person('*a* _b_ ~c~'), 'a|bold ¦   ¦ b|italic ¦   ¦ c|struck');
    expect(agent('*a* _b_ ~c~'), '*a* _b_ ~c~');
  });

  test('what only looks like it stays as it is', () {
    for (final s in [
      'my_file_name.dart and __init__.py',
      'src/**/*.dart and lib/**/test/**',
      '2 ** 3 ** 4',
      '2 * 3 * 4',
      '#156 is done',
      '#hashtag',
      '-5 degrees',
      '--all and -v',
      '1. first\n2. second',
      '**',
      '****',
      '-> next',
      'a > b',
      '~/a and ~/b',
      '[x](javascript:alert)',
      '',
    ]) {
      expect(shownText(s, agent: true), s);
      expect(shownText(s, agent: false), s);
    }
  });

  test('a link can not pretend to go somewhere else', () {
    expect(shownText('[https://bank.example](https://evil.example/a)', agent: false), 'https://bank.example (https://evil.example/a)');
    expect(shownText('[bank.example](https://evil.example)', agent: true), 'bank.example (https://evil.example)');
    expect(shownText('[a.example](https://a.example/b)', agent: true), 'a.example');
  });
}
