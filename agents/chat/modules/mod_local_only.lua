-- mod_local_only: a component that only local JIDs may talk to. Loaded on the
-- Claude bot and upload components, which also have s2s disabled
-- (prosody.cfg.lua); this catches anything from another server that still
-- reaches them (e.g. relayed over a stream to the chat server's own name). The bot's
-- own OWNER_JID check (bot.py) is the third layer.

local st = require "prosody.util.stanza";
local jid = require "prosody.util.jid";

local refused = module:metric("counter", "refused", "", "Stanzas from other servers refused", {});
refused:with_labels():add(0); -- so the first refusal shows up in increase()

local function local_only(event)
	local stanza = event.stanza;
	local from_host = stanza.attr.from and jid.host(stanza.attr.from);
	if from_host and prosody.hosts[from_host] then return; end
	if stanza.attr.type ~= "error" and stanza.attr.type ~= "result" and stanza.name ~= "presence" then
		event.origin.send(st.error_reply(stanza, "cancel", "service-unavailable"));
	end
	refused:with_labels():add(1);
	module:log("warn", "Refused %s from %s", stanza.name, tostring(stanza.attr.from));
	return true;
end

for _, name in ipairs({ "message", "presence", "iq" }) do
	for _, kind in ipairs({ "bare", "full", "host" }) do
		module:hook(name.."/"..kind, local_only, 1000);
	end
end
