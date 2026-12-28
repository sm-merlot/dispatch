-- The chat server of one's own agents: one account, and the agents as its
-- contacts. DISPATCH_HOST is its name, start.sh checks the settings.

local host = ENV_DISPATCH_HOST

admins = {}
data_path = "/var/lib/prosody"
log = { info = "*console" }
plugin_paths = { "/opt/dispatch/modules" }

modules_enabled = {
  "roster"; "saslauth"; "tls"; "disco"; "carbons"; "pep"; "private";
  "blocklist"; "vcard4"; "vcard_legacy"; "ping";
  "mam"; "smacks"; "csi_simple"; "bookmarks"; "limits"; "http";
  -- Notifications: it tells dispatch-push.merlot.family that there is
  -- something new, never what.
  "cloud_notify"; "dialback";
}
push_notification_with_body = false
push_notification_with_sender = false

allow_registration = false
c2s_require_encryption = true
-- Only outwards, for the notifications: nothing leads in here (compose.yaml).
s2s_require_encryption = true
s2s_secure_auth = true
authentication = "internal_hashed"
storage = "internal"
archive_expires_after = "1y"
default_archive_policy = true
limits = { c2s = { rate = "200kb/s"; burst = "2s" } }
certificates = "/run/dispatch/certs"

-- Files. The door passes them on, with TLS.
http_ports = { 5280 }
http_interfaces = { "*" }
https_ports = {}
http_external_url = "https://" .. host .. "/"
trusted_proxies = { "0.0.0.0/0" }

-- The bot runs in the same container.
component_ports = { 5347 }
component_interfaces = { "127.0.0.1" }

VirtualHost(host)
  modules_enabled = { "contact_names", "clear_chat" }
  contact_names_host = "claude." .. host
  clear_chat_with = { "claude." .. host }
  clear_chat_files = "upload." .. host

Component("upload." .. host) "http_file_share"
  modules_disabled = { "s2s" }
  modules_enabled = { "local_only" }
  http_host = host
  http_file_share_size_limit = 50 * 1024 * 1024
  http_file_share_expires_after = 30 * 86400
  http_file_share_access = { "claude." .. host }

-- Every agent is a contact here: general@claude.<host>.
Component("claude." .. host)
  modules_disabled = { "s2s" }
  modules_enabled = { "local_only" }
  component_secret = "local-only"
