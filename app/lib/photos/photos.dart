import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart' show XFile;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A photo on the device, with a small picture of it.
typedef NewPhoto = ({int id, Uint8List thumbnail});

/// The device's side: Photos.kt. Nothing yet on Apple's systems.
class PhotoDevice {
  const PhotoDevice();
  static const _channel = MethodChannel('dispatch/photos');

  /// Whether the app may see all photos. Null where it can't work.
  Future<bool?> allowed() => _call('allowed');

  /// Asks the user, unless they were asked before.
  Future<bool?> ask() => _call('ask');

  /// The newest one the camera took since then.
  Future<NewPhoto?> latest(DateTime since) async {
    final found = await _call<Map<Object?, Object?>>('latest', since.millisecondsSinceEpoch ~/ 1000);
    return found == null ? null : (id: found['id']! as int, thumbnail: found['thumbnail']! as Uint8List);
  }

  /// A copy, for the caller to delete. Null when it is gone.
  Future<XFile?> copy(int id) async {
    final file = await _call<Map<Object?, Object?>>('copy', id);
    return file == null ? null : XFile(file['path']! as String, mimeType: file['mime'] as String?);
  }

  static Future<T?> _call<T>(String method, [Object? argument]) async {
    try {
      return await _channel.invokeMethod<T>(method, argument);
    } on MissingPluginException {
      return null;
    }
  }
}

final photoDeviceProvider = Provider<PhotoDevice>((_) => const PhotoDevice());

/// Whether to offer a photo that was just taken: only when the user switched
/// it on, and allows it. Null where it can't work.
class OfferPhotos extends AsyncNotifier<bool?> {
  static const _key = 'offer_photos';

  @override
  Future<bool?> build() async {
    final allowed = await ref.watch(photoDeviceProvider).allowed();
    if (allowed == null) return null;
    return allowed && ((await SharedPreferences.getInstance()).getBool(_key) ?? false);
  }

  /// False when the user doesn't let the app see the photos.
  Future<bool> set(bool on) async {
    final allowed = !on || await ref.read(photoDeviceProvider).ask() == true;
    if (!allowed) return false;
    await (await SharedPreferences.getInstance()).setBool(_key, on);
    if (ref.mounted) state = AsyncData(on);
    return true;
  }
}

final offerPhotosProvider = AsyncNotifierProvider<OfferPhotos, bool?>(OfferPhotos.new);

/// The photo to offer, if there is one: taken in the last minutes, and neither
/// taken up nor waved away.
class PhotoOffer extends Notifier<NewPhoto?> {
  static const _fresh = Duration(minutes: 5);

  /// Ids only go up.
  int _done = -1;

  @override
  NewPhoto? build() {
    ref.listen(offerPhotosProvider, (_, on) {
      if (on.value != true) state = null;
    });
    return null;
  }

  /// When a chat comes in front.
  Future<void> look() async {
    if (await ref.read(offerPhotosProvider.future) != true) return;
    final photo = await ref.read(photoDeviceProvider).latest(DateTime.now().subtract(_fresh));
    if (!ref.mounted) return;
    if (photo == null || photo.id <= _done) {
      state = null;
    } else if (photo.id != state?.id) {
      state = photo;
    }
  }

  void dismiss() {
    if (state case final photo?) _done = photo.id;
    state = null;
  }

  /// Hands [use] the photo as a file.
  Future<void> take(Future<void> Function(List<XFile>) use) async {
    final photo = state;
    if (photo == null) return;
    dismiss();
    final file = await ref.read(photoDeviceProvider).copy(photo.id);
    if (file == null) return;
    try {
      await use([file]);
    } finally {
      File(file.path).parent.delete(recursive: true).ignore();
    }
  }
}

final photoOfferProvider = NotifierProvider<PhotoOffer, NewPhoto?>(PhotoOffer.new);
