run_as_root = true
modules_enabled = { "roster";"saslauth";"tls";"disco";"carbons";"pep";"private";"blocklist";"vcard4";"vcard_legacy";"ping";"mam";"smacks";"csi_simple";"bookmarks" }
allow_registration = false
authentication = "internal_hashed"
storage = "internal"
data_path = "/tmp/pd"
pidfile = "/tmp/prosody.pid"
default_archive_policy = true
log = { info = "/tmp/prosody.log" }
certificates = "/tmp/certs"
c2s_require_encryption = true
http_ports = { 5280 }
https_ports = {}
VirtualHost "localhost"
Component "upload.localhost" "http_file_share"
  http_host = "localhost"
  http_external_url = "http://localhost:5280/"
Component "groups.localhost" "muc"
  modules_enabled = { "muc_mam" }
  restrict_room_creation = "local"
  muc_room_default_members_only = true
  muc_room_default_public = false
  muc_room_default_persistent = true
  muc_room_default_whois = "anyone"
