import 'dart:async';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

/// What finds who is in a picture on Windows (cutout.cpp): too large to come
/// with the app for all who never make a sticker. See tool/cutout_model.py.
const _from = 'https://github.com/sm-merlot/dispatch/releases/download/cutout-model-1/isnet-cutout.onnx';
const _sum = '24d99ec9290e3812e7da46c93659f48a95eafa207725a05866024220f9734097';

Future<File>? _getting;

/// The file with it, downloaded the first time. Throws when that doesn't work.
Future<File> cutoutModel(Directory folder, {http.Client Function() web = http.Client.new, String sum = _sum}) =>
    _getting ??= _get(folder, web, sum).whenComplete(() => _getting = null);

Future<File> _get(Directory folder, http.Client Function() web, String sum) async {
  final file = File(p.join(folder.path, 'cutout-${sum.substring(0, 8)}.onnx'));
  if (await file.exists()) return file;
  await folder.create(recursive: true);
  final client = web();
  final half = File('${file.path}.part');
  try {
    final answer = await client.send(http.Request('GET', Uri.parse(_from))).timeout(const Duration(seconds: 20));
    if (answer.statusCode != 200) throw HttpException('${answer.statusCode}');
    final to = half.openWrite();
    try {
      await to.addStream(answer.stream.timeout(const Duration(seconds: 30)));
    } finally {
      await to.close();
    }
    final sink = Sha256().newHashSink();
    await half.openRead().forEach(sink.add);
    sink.close();
    final is_ = [for (final b in (await sink.hash()).bytes) b.toRadixString(16).padLeft(2, '0')].join();
    if (is_ != sum) throw const HttpException('Not the file it should be');
    return await half.rename(file.path);
  } finally {
    client.close();
    if (await half.exists()) await half.delete();
  }
}
