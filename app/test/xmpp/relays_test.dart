import 'package:client/xmpp/relays.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moxxmpp/moxxmpp.dart';

void main() {
  test('reads the relays that the chat server names', () {
    final all = Relay.read(XMLNode.fromString("<iq type='result'><services xmlns='urn:xmpp:extdisco:2'>"
        "<service type='stun' host='turn.example.org' port='3478' transport='udp'/>"
        "<service type='turn' host='turn.example.org' port='3478' transport='tcp' username='17:me' password='x+/=' expires='2026-12-26T10:00:00Z' restricted='1'/>"
        "<service type='turns' host='2001:db8::1' port='443' transport='tcp' username='u' password='p'/>"
        "<service type='ftp' host='files.example.org'/><service type='turn'/>"
        '</services></iq>'));
    expect([for (final r in all) r.url],
        ['stun:turn.example.org:3478', 'turn:turn.example.org:3478?transport=tcp', 'turns:[2001:db8::1]:443?transport=tcp']);
    expect((all[1].username, all[1].password, all[1].until), ('17:me', 'x+/=', DateTime.utc(2026, 12, 26, 10)));
    expect(Relay.read(XMLNode.fromString("<iq type='result'/>")), isEmpty);
  });
}
