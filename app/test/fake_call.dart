import 'package:client/calls/media.dart';
import 'package:client/calls/system.dart';
import 'package:flutter/widgets.dart';

class FakeSound extends CallMedia {
  /// What the other side said.
  String? heard;
  bool muted = false, loud = false, closed = false;

  /// The microphone may not be used.
  bool refused = false;

  @override
  Future<String> offer() async => refused ? throw NoMicrophone() : 'offer';
  @override
  Future<String> answer(String offer) async {
    if (refused) throw NoMicrophone();
    heard = offer;
    return 'answer';
  }

  @override
  Future<void> accept(String answer) async => heard = answer;
  @override
  void mute(bool on) => muted = on;
  @override
  Future<void> speaker(bool on, {bool unlessHeadset = false}) async => loud = on;

  List<CallDevice> there = const [];
  @override
  final chosen = <DeviceKind, String>{};
  @override
  Future<List<CallDevice>> devices() async => there;
  @override
  Future<void> use(CallDevice device) async => chosen[device.kind] = device.id;

  /// The camera may not be used.
  bool blind = false;
  bool films = false;
  int flips = 0;
  @override
  Future<void> camera(bool on) async {
    if (on && blind) throw NoCamera();
    films = on;
    shows = false;
  }

  /// Sends less.
  bool saves = false;
  @override
  Future<void> save(bool on) async => saves = on;

  /// The user lets it show the screen.
  bool allows = true;
  bool shows = false;
  Screen? shown;
  @override
  Future<bool> askForScreen() async => allows;
  @override
  Future<List<Screen>> screens() async => const [Screen('1', 'Whole screen'), Screen('2', 'Holiday plans', window: true)];
  @override
  Future<void> show(Screen? what) async {
    films = false;
    shows = true;
    shown = what;
  }

  @override
  Future<void> flip() async => flips++;
  @override
  Widget picture({required bool mine, bool whole = false}) => ColoredBox(color: mine ? const Color(0xFF557799) : const Color(0xFF997755), child: Center(child: Text(mine ? 'my picture' : 'their picture')));
  @override
  Future<void> close() async => closed = true;
}

class FakeRinger implements Ringer {
  FakeRinger(this._heard);
  final void Function(bool on) _heard;
  @override
  Future<void> start() async => _heard(true);
  @override
  Future<void> stop() async => _heard(false);
}

class FakeSystem implements CallSystem {
  final did = <String>[];
  OpenedFor? opened;
  @override
  void Function()? onOpened;
  @override
  void Function()? onHangUp;
  @override
  void Function(bool on)? onMute;

  /// Calls that the system rings for, when it does.
  List<String>? rung;
  @override
  Future<bool> rings(String id, String chat, String name, {required bool video}) async {
    rung?.add('$id $name $video');
    return rung != null;
  }

  @override
  Future<void> answering(String id) async => did.add('answering $id');
  @override
  Future<void> ended(String id) async => did.add('ended $id');
  @override
  Future<void> muted(bool on) async => did.add('muted $on');
  @override
  final floating = ValueNotifier(false);
  @override
  final metered = ValueNotifier(false);
  bool watching = false;
  @override
  Future<void> watches(bool on) async => watching = on;
  @override
  Future<bool> costs() async => metered.value;
  bool floatsNow = false;
  @override
  Future<void> floats(bool on) async => floatsNow = on;
  @override
  Future<OpenedFor?> take() async {
    final it = opened;
    opened = null;
    return it;
  }

  @override
  void putBack(OpenedFor it) => opened = it;

  @override
  Future<void> ringing() async => did.add('ringing');
  @override
  Future<void> covered() async => did.add('covered');
  @override
  Future<void> awake(bool on) async => did.add('awake $on');
  @override
  Future<void> talking(String name) async => did.add('talking $name');
  @override
  Future<bool> shows(bool on) async {
    did.add('shows $on');
    return true;
  }

  @override
  Future<void> near(bool on) async => did.add('near $on');
  @override
  Future<void> over() async => did.add('over');
  @override
  Future<bool> allowed() async => true;
  @override
  Future<void> allow() async {}
}
