# Risk spikes, 2026-12-23

Kept as a record for the chat milestones; not built or tested by CI, and test-server only (`common.dart` accepts any certificate).

- `xmpp.dart`: moxxmpp against a local Prosody (`up.sh`, in a Flutter pod): login, carbons, receipts, markers, reactions, corrections, resumption, archive.
- `omemo.dart`: OMEMO as Conversations and Yapnest speak it (`eu.siacs.conversations.axolotl`), with libsignal_protocol_dart, against slixmpp-omemo's `examples/echo_client.py`.

To run them again: `pubspec.yaml` expects a checkout of <https://codeberg.org/moxxy/moxxmpp> at `../moxxmpp` with its `xep_0384` module, export and `omemo_dart` dependency removed (it pins an older protobuf than libsignal), and `moxxmpp_socket_tcp`'s SDK limit raised to `<4.0.0`. The Dart files go in `bin/`, the two server files in `srv/`.
