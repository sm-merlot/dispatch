import 'dart:async';

import 'media.dart';

/// Another device in a group call.
class Fellow {
  Fellow(this.by, this.who);

  /// The device's name of the moment, and whose it is.
  final String by, who;

  /// As it says of itself.
  bool muted = false, camera = false, screen = false, less = false;

  /// How large it shows the picture of each other one.
  Map<String, Shown> sees = const {};

  bool loud = false, connected = false;

  /// How often it was looked for since it was last heard of.
  int quiet = 0;

  /// It says that it isn't connected with this device, and how often that was
  /// so while this one thought otherwise.
  bool apart = false;
  int unlike = 0;

  /// For [GroupCalls]: whether a connection was begun, and how often anew.
  bool tried = false;
  int again = 0;
  Timer? patience;
}

/// A call in a group, as it is now: also for who isn't in it.
class GroupCall {
  GroupCall(this.id, this.chat, this.since);
  final String id, chat;

  /// When the first one began it.
  DateTime since;

  /// The others in it, by their device's name.
  final people = <String, Fellow>{};

  /// Who spoke last, or is to stay large: see [front].
  String? spoke, pinned;

  /// Who is shown large: the one the user chose, a screen, or who speaks.
  Fellow? get front =>
      people[pinned] ??
      people.values.where((f) => f.screen).firstOrNull ??
      people[spoke] ??
      people.values.where((f) => f.camera).firstOrNull ??
      people.values.firstOrNull;

  /// More would be too much for a phone: each sends to each other one.
  static const most = 5;
  bool get full => people.length >= most;
}
