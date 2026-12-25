import 'package:client/calls/media.dart';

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
  Future<void> speaker(bool on) async => loud = on;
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
