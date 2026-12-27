import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moxxmpp/moxxmpp.dart' show Stanza, XMLNode;

import '../xmpp/link.dart';
import 'client.dart';
import 'state.dart';
import '../usage/usage.dart';
import '../words/tr.dart';

const accountsNs = 'urn:merlot:accounts:0';

/// Someone with an account on the chat server.
typedef ServerAccount = ({String user, DateTime? created, bool locked, bool fixed, int files});

/// A link that still works: to make an account, or for [user] to choose a new
/// password. With a [group] it is for [most] people, who are in that group from
/// the start; so many have [joined].
typedef AccountLink = ({String token, String url, String? user, DateTime ends, String? group, int most, int joined});

/// Somebody told about somebody.
typedef AccountReport = ({String id, String by, String about, String text, DateTime? at});

typedef ServerAccounts = ({List<ServerAccount> all, List<AccountLink> links, List<AccountReport> reports});

/// What the server's mod_accounts does. Throws [LinkError].
class AccountsAdmin {
  const AccountsAdmin(this._client);
  final ChatClient _client;

  Future<XMLNode> _ask(String type, String what, [Map<String, String> about = const {}]) =>
      _client.ask(Stanza.iq(type: type, children: [XMLNode.xmlns(tag: what, xmlns: accountsNs, attributes: about)]));

  static DateTime? _time(Object? seconds) => switch (int.tryParse('$seconds')) {
        null => null,
        final s => DateTime.fromMillisecondsSinceEpoch(s * 1000),
      };

  Future<ServerAccounts> list() async {
    final found = (await _ask('get', 'accounts')).firstTag('accounts', xmlns: accountsNs);
    return (
      all: [
        for (final a in found?.findTags('account') ?? const <XMLNode>[])
          (
            user: '${a.attributes['user']}',
            created: _time(a.attributes['created']),
            locked: a.attributes['locked'] == 'true',
            fixed: a.attributes['fixed'] == 'true',
            files: int.tryParse('${a.attributes['files']}') ?? 0,
          ),
      ]..sort((a, b) => a.user.compareTo(b.user)),
      links: [
        for (final l in found?.findTags('link') ?? const <XMLNode>[])
          if (_time(l.attributes['ends']) case final ends?)
            (token: '${l.attributes['token']}', url: '${l.attributes['url']}', user: l.attributes['user'] as String?, ends: ends,
              group: l.attributes['group'] as String?, most: int.tryParse('${l.attributes['most']}') ?? 1, joined: int.tryParse('${l.attributes['joined']}') ?? 0),
      ]..sort((a, b) => a.ends.compareTo(b.ends)),
      reports: [
        for (final r in found?.findTags('report') ?? const <XMLNode>[])
          (id: '${r.attributes['id']}', by: '${r.attributes['by']}', about: '${r.attributes['about']}', text: r.innerText(), at: _time(r.attributes['at'])),
      ],
    );
  }

  /// Where the server says what it does with data. Null when it has no such page.
  Future<Uri?> privacyPage() async {
    final about = (await _ask('get', 'about')).firstTag('about', xmlns: accountsNs);
    final page = Uri.tryParse(about?.attributes['privacy'] as String? ?? '');
    return page != null && page.isScheme('https') && page.host.isNotEmpty ? page : null;
  }

  Future<String> _link(String what, [Map<String, String> about = const {}]) async {
    final link = (await _ask('set', what, about)).firstTag('link', xmlns: accountsNs);
    return link?.attributes['url'] as String? ?? (throw LinkError(tr('The server didn\'t create a link.')));
  }

  /// The address of a page where one person makes an account.
  Future<String> invite() {
    used(Feature.invite);
    return _link('invite');
  }

  /// The address of a page where [most] people make an account and are in
  /// [group]. Whoever has an account can join there too, and doesn't count.
  Future<String> inviteGroup(String group, int most) {
    used(Feature.invite);
    return _link('invite', {'group': group, 'most': '$most'});
  }

  /// Changes for how many people a group's link is.
  Future<void> allow(String token, int most) => _ask('set', 'allow', {'token': token, 'most': '$most'});

  /// The address of a page where [user] chooses a new password.
  Future<String> reset(String user) => _link('reset', {'user': user});

  Future<void> withdraw(String token) => _ask('set', 'withdraw', {'token': token});
  Future<void> lock(String user, bool on) => _ask('set', on ? 'lock' : 'unlock', {'user': user});
  Future<void> delete(String user) => _ask('set', 'delete', {'user': user});

  /// Joins the group of a link.
  Future<void> join(String token) => _ask('set', 'join', {'token': token});

  /// Deletes one's own account.
  Future<void> leave(String password) => _ask('set', 'leave', {'password': password});

  /// Tells those who manage the server about somebody, or what they wrote.
  Future<void> report(String about, String text) => _client.ask(Stanza.iq(type: 'set', children: [
        XMLNode.xmlns(tag: 'report', xmlns: accountsNs, attributes: {'about': about}, children: [XMLNode(tag: 'text', text: text)]),
      ]));

  /// A report is dealt with.
  Future<void> settled(String report) => _ask('set', 'settled', {'report': report});

  /// One's own. The other devices are signed out.
  Future<void> password(String old, String now) => _ask('set', 'password', {'old': old, 'new': now});
}

final accountsAdminProvider = Provider<AccountsAdmin?>((ref) => switch (ref.watch(chatProvider)) {
      null => null,
      final client => AccountsAdmin(client),
    });

/// Everyone on the chat server. An error for who doesn't manage it.
final serverAccountsProvider = FutureProvider.autoDispose<ServerAccounts>(
    (ref) => ref.watch(accountsAdminProvider)?.list() ?? (throw LinkError(tr('Not signed in.'))),
    retry: (_, _) => null);

final privacyPageProvider = FutureProvider.autoDispose<Uri?>((ref) async => ref.watch(accountsAdminProvider)?.privacyPage(), retry: (_, _) => null);
