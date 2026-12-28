-- mod_clear_chat: lets people empty one of their chats on the server: its
-- messages in their archive, and its files. Only chats with the addresses and
-- hosts in clear_chat_with.
--   <iq type="set"><clear xmlns="urn:merlot:clear-chat:0" with="home@claude...">
--     <file url="https://..."/>  one the server can't see: in encrypted messages
--     <keep url="https://..."/>  one that is in another chat too
--
-- The messages are emptied, not removed. An app asks the archive for what came
-- after the last message it has: were that one gone, it would have to start
-- over, and it can't decrypt other chats' old messages a second time.
--
-- Every device of the account then gets this, now or from the archive. It is
-- from the account itself, which nobody else can send:
--   <message from="me@..." to="me@..."><cleared xmlns="urn:merlot:clear-chat:0"
--     with="home@claude..." stamp="..."/></message>

local datamanager = require "prosody.util.datamanager";
local datetime = require "prosody.util.datetime";
local id = require "prosody.util.id";
local jid = require "prosody.util.jid";
local st = require "prosody.util.stanza";
local now = require "prosody.util.time".now;

local xmlns = "urn:merlot:clear-chat:0";
local host = module.host;
local allowed = module:get_option_set("clear_chat_with", {});
local upload_host = module:get_option_string("clear_chat_files");
local store = module:get_option_string("archive_store", "archive");

-- The archive's own functions rewrite all of it for each message.
assert(module:get_option_string("storage", "internal") == "internal", "mod_clear_chat works on internal storage only");

-- Calls found(url) for each address in a stored stanza.
local function each_url(item, found)
	for _, part in ipairs(item) do
		if type(part) == "table" then
			each_url(part, found);
		elseif part:find("://", 1, true) then
			for url in part:gmatch("https?://[^%s<>\"]+") do found(url); end
		end
	end
end

-- Empties the chat in one archive. Returns how many messages, and all that is
-- in the archive.
local function empty(username, with, found)
	local items, err = datamanager.list_load(username, host, store);
	if not items then
		if err then return nil, err; end
		return 0, {};
	end
	local count = 0;
	for i, item in ipairs(items) do
		if item.with == with then
			if found then each_url(item, found); end
			local attr = item.attr;
			local bare = st.preserialize(st.message({ from = attr.from, to = attr.to, type = attr.type })
				:tag("emptied", { xmlns = xmlns }));
			bare.key, bare.when, bare.with, bare.attr.stamp = item.key, item.when, item.with, attr.stamp;
			items[i] = bare;
			count = count + 1;
		end
	end
	if count > 0 then
		local ok, store_err = datamanager.list_store(username, host, store, items);
		if not ok then return nil, store_err; end
	end
	return count, items;
end

-- Deletes those of the files that one of the two uploaded and that are in no
-- other chat. urls: address -> true.
local function delete_files(urls, keep, owner, with)
	if not upload_host or not next(urls) then return 0; end
	local uploads = module:context(upload_host):open_store("uploads", "archive");
	local all, err = uploads:find(nil);
	if not all then
		module:log("error", "Can't read the list of files: %s", err);
		return 0;
	end
	local mine = {};
	for slot, _, _, uploader in all do
		if uploader == owner or uploader == with or uploader == jid.host(with) then mine[slot] = true; end
	end
	local function each_slot(url, found)
		for part in url:gmatch("[^/?#]+") do
			if mine[part] then found(part); end
		end
	end
	local slots = {};
	for url in pairs(urls) do each_slot(url, function (slot) slots[slot] = true; end); end
	for url in pairs(keep) do each_slot(url, function (slot) slots[slot] = nil; end); end
	local count = 0;
	for slot in pairs(slots) do
		local path = datamanager.getpath(slot, upload_host, "http_file_share", "bin");
		local ok, remove_err = os.remove(path);
		-- Never uploaded, or gone already: then only its entry is left.
		if ok or not io.open(path) then
			uploads:delete(nil, { key = slot });
			count = count + 1;
		else
			module:log("error", "Can't delete %s: %s", path, remove_err);
		end
	end
	return count;
end

module:hook("iq-set/self/" .. xmlns .. ":clear", function (event)
	local origin, stanza = event.origin, event.stanza;
	local clear = stanza.tags[1];
	local with = jid.prep(clear.attr.with);
	if not with or not jid.node(with) or jid.resource(with) then
		origin.send(st.error_reply(stanza, "modify", "bad-request"));
		return true;
	end
	if not (allowed:contains(with) or allowed:contains(jid.host(with))) then
		origin.send(st.error_reply(stanza, "auth", "forbidden"));
		return true;
	end
	local username = origin.username;
	local owner = username .. "@" .. host;
	local urls, keep = {}, {};
	for tag in clear:childtags() do
		local url = tag.attr.url;
		if url and tag.name == "file" then urls[url] = true; end
		if url and tag.name == "keep" then keep[url] = true; end
	end
	local count, items = empty(username, with, function (url) urls[url] = true; end);
	if not count then
		module:log("error", "Can't clear a chat of %s: %s", username, items);
		origin.send(st.error_reply(stanza, "wait", "internal-server-error"));
		return true;
	end
	local stamp = now();
	for _, item in ipairs(items) do
		each_url(item, function (url) keep[url] = true; end);
	end
	-- A bot with an account of its own has the chat too.
	local other, other_host = jid.split(with);
	if other_host == host then empty(other, owner); end
	local files = delete_files(urls, keep, owner, with);
	module:log("info", "%s cleared a chat: %d messages, %d files", username, count, files);

	local function cleared(to)
		return st.message({ from = owner, to = to, type = "chat", id = id.long() })
			:tag("cleared", { xmlns = xmlns, with = with, stamp = datetime.datetime(stamp) }):up()
			:tag("store", { xmlns = "urn:xmpp:hints" }):up();
	end
	module:send(cleared(owner));
	-- The agents' bot keeps the start of the last messages.
	local component = prosody.hosts[other_host];
	if component and component.type == "component" then module:send(cleared(with)); end
	origin.send(st.reply(stanza):tag("cleared", { xmlns = xmlns, messages = tostring(count), files = tostring(files) }));
	return true;
end);
