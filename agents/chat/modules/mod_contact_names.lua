-- mod_contact_names: gives a session's contact its display name ("Cloud Drive
-- Sync") in the roster of whoever has it. The bot sends the name as a nickname
-- (XEP-0172) in every presence, but clients prefer the roster's name and show
-- the bare address ("cloud-drive-sync") when it is empty. Only fills an empty
-- name, so a contact renamed in a client stays renamed.

local jid = require "prosody.util.jid";
local rostermanager = require "prosody.core.rostermanager";

local contacts_host = module:get_option_string("contact_names_host");

local function fill_name(event)
	local stanza = event.stanza;
	local contact = jid.bare(stanza.attr.from);
	if not contact or jid.host(contact) ~= contacts_host then return; end
	local nick = stanza:get_child_text("nick", "http://jabber.org/protocol/nick");
	if not nick or nick == "" then return; end
	local username, host = jid.split(stanza.attr.to);
	local user = username and prosody.hosts[host] and prosody.hosts[host].sessions[username];
	local item = user and user.roster and user.roster[contact];
	if not item or (item.name and item.name ~= "") then return; end
	item.name = nick;
	rostermanager.save_roster(username, host, user.roster, contact);
	rostermanager.roster_push(username, host, contact);
	module:log("info", "Named %s \"%s\" for %s", contact, nick, username);
end

module:hook("presence/bare", fill_name, 500);
module:hook("presence/full", fill_name, 500);
