# Dispatch with your own chat server

Dispatch works with any XMPP server that has the usual extensions. Sign in with your address and password: name@example.org.

## What the server needs

| For | Extension | Prosody | ejabberd |
| --- | --- | --- | --- |
| Messages from while you were away, and on your other devices | XEP-0313, XEP-0280 | `mam`, `carbons` | `mod_mam`, `mod_carboncopy` |
| Encryption, pictures of people | XEP-0163 | `pep` | `mod_pubsub` with the plugin `pep` |
| Pictures, files and voice messages | XEP-0363 | `http_file_share` | `mod_http_upload` |
| Groups | XEP-0045 | `muc`, `muc_mam` | `mod_muc` |
| Connections that drop now and then | XEP-0198 | `smacks` | `mod_stream_mgmt` |
| Notifications | XEP-0357 | `cloud_notify` | `mod_push` |
| Calls between two networks | XEP-0215, and a TURN server | `turn_external` | `mod_stun_disco` |

A server at another address than its domain is found by the domain's SRV record: `_xmpp-client._tcp.example.org`.

Calls, games, polls and the like only work between people who both use Dispatch.

## Notifications

Only whoever makes an app can send notifications to it through Apple and Google. So your server tells ours that there is something new for a device, and ours passes that on.

1. Turn on push notifications. In Prosody 13, add `"cloud_notify"` to `modules_enabled` (before that it is a community module). In ejabberd, add `mod_push: {}` to `modules`.
2. Let your server connect to other servers (port 5269 outwards). It has to reach `dispatch-push.merlot.family`.
3. Restart it, then open Dispatch. It arranges the rest by itself.

Under Settings, People says so when your server can't send any.

What our server gets to know: that there is something new for a device, when, and which server says so. It keeps a code from Apple or Google for the device, and the app's version. It is told your address when the app registers, but doesn't keep it. If your server adds the sender or the text to what it tells, that isn't looked at: Prosody and ejabberd let you turn that off.

The notification only says "New message". A call shows up as one too: it doesn't ring while the app is closed.

## GIFs

They come from GIPHY and need a key. Make one at developers.giphy.com and enter it under Settings, GIFs.

## What the app counts

Once a day the app sends to `board.merlot.family` how often features were used (stickers, calls, games and so on), with the app's version and language and the kind of device. With them goes a short code made from the name of your chat server: it tells servers apart, but fits thousands of names. There are no names, addresses, chats, contents or ids in it, and nothing goes through your server. Everybody can turn it off in the settings, under "Count what is used".
