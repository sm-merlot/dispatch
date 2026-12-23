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
VirtualHost "localhost"
