import '../api/models.dart';
import 'client.dart';
import 'store.dart';

/// Who a chat is with.
sealed class Peer {
  const Peer();

  /// Tells one from another. An address has an @, an agent's name has none.
  String get key;
  String get title;
  String address(ChatClient client);
}

class AgentPeer extends Peer {
  const AgentPeer(this.session);

  /// As it was when this was made.
  final Session session;
  @override
  String get key => session.name;
  @override
  String get title => session.title;
  @override
  String address(ChatClient client) => client.address(session.name);
}

class PersonPeer extends Peer {
  const PersonPeer(this.contact);

  /// As it was when this was made.
  final Contact contact;
  @override
  String get key => contact.address;
  @override
  String get title => contact.title;
  @override
  String address(ChatClient client) => contact.address;
}
