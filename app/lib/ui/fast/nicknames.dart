import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../games/brawl.dart';
import '../../words/tr.dart';

/// What the user calls each of the characters, on this device. It floats above
/// them in all the fast games, for the others too.
class Nicknames extends ValueNotifier<Map<String, String>> {
  Nicknames() : super(const {});
  static const _key = 'nicknames', most = 14;

  Future<void> load() async {
    try {
      final kept = jsonDecode((await SharedPreferences.getInstance()).getString(_key) ?? '{}') as Map<String, Object?>;
      value = {for (final MapEntry(:key, :value) in kept.entries) if (value is String) key: value};
    } on FormatException {
      // Then they have none.
    }
  }

  String of(Fighter f) => value[f.name] ?? '';

  Future<void> name(Fighter f, String nickname) async {
    final tidy = tidied(nickname);
    value = {...value, f.name: tidy}..removeWhere((_, name) => name.isEmpty);
    await (await SharedPreferences.getInstance()).setString(_key, jsonEncode(value));
  }

  /// On one line, and short enough to float. Also for what others send.
  static String tidied(Object? name) => name is! String ? '' : name.replaceAll(RegExp(r'\s+'), ' ').trim().characters.take(most).toString();
}

final nicknames = Nicknames();

/// Who the user was last, in any of the games. They begin as that one again.
class Favourite extends ValueNotifier<Fighter> {
  Favourite() : super(Fighter.dot);
  static const _key = 'character';

  Future<void> load() async => value = Fighter.values.asNameMap()[(await SharedPreferences.getInstance()).getString(_key)] ?? Fighter.dot;

  Future<void> take(Fighter f) async {
    value = f;
    await (await SharedPreferences.getInstance()).setString(_key, f.name);
  }
}

final favourite = Favourite();

/// Gives the chosen character a name.
class NicknameButton extends StatelessWidget {
  const NicknameButton(this.fighter, {super.key});
  final Fighter fighter;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: nicknames,
        builder: (context, _, _) => TextButton.icon(
          style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
          icon: const Icon(Icons.sell_outlined, size: 16),
          label: Text(nicknames.of(fighter).isEmpty ? tr('Give {0} a nickname', [fighter.title]) : '“${nicknames.of(fighter)}”'),
          onPressed: () async {
            final name = await askNickname(context, fighter, nicknames.of(fighter));
            if (name != null) await nicknames.name(fighter, name);
          },
        ),
      );
}

/// Null when it is left as it was.
Future<String?> askNickname(BuildContext context, Fighter fighter, String now) => showDialog<String>(context: context, builder: (_) => _Naming(fighter, now));

class _Naming extends StatefulWidget {
  const _Naming(this.fighter, this.now);
  final Fighter fighter;
  final String now;

  @override
  State<_Naming> createState() => _NamingState();
}

class _NamingState extends State<_Naming> {
  late final _name = TextEditingController(text: widget.now);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        scrollable: true,
        title: Text(tr('Nickname of {0}', [widget.fighter.title])),
        content: TextField(
          controller: _name,
          autofocus: true,
          maxLength: Nicknames.most,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(helperText: tr('Everyone in the game sees it')),
          onSubmitted: (name) => Navigator.of(context).pop(name),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.of(context).pop(_name.text), child: Text(tr('Save'))),
        ],
      );
}

/// The seat in the last room with others: with its key one can go back to it,
/// also when the app was closed in the meantime.
class LastSeat extends ValueNotifier<({String room, String key})?> {
  LastSeat() : super(null);
  static const _key = 'last-seat';

  Future<void> load() async {
    if ((await SharedPreferences.getInstance()).getStringList(_key) case [final room, final key]) value = (room: room, key: key);
  }

  String? keyFor(String room) => value?.room == room ? value!.key : null;

  Future<void> take(String room, String key) async {
    if (keyFor(room) == key) return;
    value = (room: room, key: key);
    await (await SharedPreferences.getInstance()).setStringList(_key, [room, key]);
  }
}

final lastSeat = LastSeat();
