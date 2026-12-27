import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../words/tr.dart';

/// The page behind an invitation, or behind a link for a new password: the
/// first one in [text]. It may be packed in a link that opens the app, or in
/// what Google Play hands over. Null without one.
Uri? invitationIn(String text) {
  for (final word in text.split(RegExp(r'\s+'))) {
    var link = Uri.tryParse(word.startsWith('invite=') ? word.substring(7).replaceAll('%3A', ':').replaceAll('%2F', '/') : word);
    if (link != null && link.host == 'invite' && !link.isScheme('https')) link = Uri.tryParse(link.queryParameters['link'] ?? '');
    if (link == null || !link.isScheme('https') || link.host.isEmpty || link.userInfo.isNotEmpty) continue;
    final parts = link.pathSegments;
    if (parts.length == 2 && parts.first == 'invite' && RegExp(r'^[\w-]{10,}$').hasMatch(parts.last)) {
      return Uri(scheme: 'https', host: link.host, port: link.hasPort ? link.port : null, pathSegments: parts);
    }
  }
  return null;
}

/// What the server says of an invitation. With a [user] it is for them to
/// choose a new password; with a [group] whoever joins is in it.
typedef Invited = ({String host, String? user, String? group, int shortest});

class SignUpError implements Exception {
  const SignUpError(this.message);

  /// In the user's language.
  final String message;
}

/// What home's accounts.lua answers when it is asked for JSON. It only ever gets
/// new passwords: anyone can make a link that looks like an invitation.
class SignUp {
  const SignUp(this.link, this._http);
  final Uri link;
  final http.Client _http;

  Future<Map<String, Object?>> _ask([Map<String, String>? said]) async {
    const headers = {'Accept': 'application/json'};
    final http.Response reply;
    final Object? read;
    try {
      reply = await (said == null ? _http.get(link, headers: headers) : _http.post(link, headers: headers, body: said)).timeout(const Duration(seconds: 20));
      read = jsonDecode(utf8.decode(reply.bodyBytes));
    } on FormatException {
      throw SignUpError(tr('This link doesn\'t lead to an invitation.'));
    } on Exception {
      throw SignUpError(tr('Can\'t reach the chat server. Try again in a moment.'));
    }
    if (read is! Map<String, Object?>) throw SignUpError(tr('This link doesn\'t lead to an invitation.'));
    if (read['problem'] case final String problem) throw SignUpError(_problem(problem));
    return read;
  }

  /// The server says it in English.
  static String _problem(String said) => switch (said) {
        'This link doesn\'t work any more' => tr('This link was used, or it is too old. Ask for a new one.'),
        'This invitation is full' => tr('This invitation is full. Ask whoever sent it to let more people in.'),
        'The password is too short.' => tr('The password is too short.'),
        'This password can\'t be used. Choose another one.' => tr('This password can\'t be used. Choose another one.'),
        'A name has 2 to 30 letters, digits, dots or dashes.' => tr('A name has 2 to 30 letters, digits, dots or dashes.'),
        'This name is taken.' => tr('This name is taken.'),
        _ => tr('That didn\'t work: {0}', [said]),
      };

  Future<Invited> look() async => switch (await _ask()) {
        {'host': final String host, 'shortest': final int shortest} && final said => (
            host: host,
            shortest: shortest,
            user: said['user'] as String?,
            group: said['group'] as String?,
          ),
        _ => throw SignUpError(tr('This link doesn\'t lead to an invitation.')),
      };

  /// The server's rules and what it does with data. Null when it has no such page.
  Future<Uri?> rules() async {
    final page = link.replace(path: '/privacy');
    try {
      return (await _http.get(page).timeout(const Duration(seconds: 20))).statusCode == 200 ? page : null;
    } on Exception {
      return null;
    }
  }

  /// Makes the account, or sets the new password. The address to sign in with.
  Future<String> make(String name, String password) async => switch (await _ask({'name': name, 'password': password, 'again': password})) {
        {'address': final String address} => address,
        _ => throw SignUpError(tr('This link doesn\'t lead to an invitation.')),
      };
}

final signUpProvider = Provider<SignUp Function(Uri link)>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return (link) => SignUp(link, client);
});

/// The invitation that the user tapped, until the form for it is open. The
/// system's side keeps it until it is asked for: it may have started the app.
class InvitationNotifier extends Notifier<Uri?> {
  static const _channel = MethodChannel('dispatch/links');

  @override
  Uri? build() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'opened') await _take();
    });
    ref.onDispose(() => _channel.setMethodCallHandler(null));
    unawaited(_take());
    return null;
  }

  Future<void> _take() async {
    final String? given;
    try {
      given = await _channel.invokeMethod('take');
    } on MissingPluginException {
      return; // Not on this system.
    }
    if (given != null && ref.mounted) state = invitationIn(given) ?? state;
  }

  /// Hands it over.
  Uri? take() {
    final link = state;
    state = null;
    return link;
  }
}

final invitationProvider = NotifierProvider<InvitationNotifier, Uri?>(InvitationNotifier.new);
