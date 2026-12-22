DiscordIntegration = {
	webhook_id = "",
	webhook_token = "",
	use_bot_impersonation = true,
	send_chat = true,
	send_join_leave = true,
	send_server_status = true
}

-- Set when the server is stopping or restarting, as everyone is disconnected right after
local is_shutting_down = false

local function IsWebhookConfigured()
	return DiscordIntegration.webhook_id ~= "" and DiscordIntegration.webhook_token ~= ""
end

Package.Subscribe("Load", function()
	local custom_settings = Server.GetCustomSettings()

	DiscordIntegration.webhook_id = custom_settings.discord_webhook_id or ""
	DiscordIntegration.webhook_token = custom_settings.discord_webhook_token or ""

	-- Enabled by default
	DiscordIntegration.use_bot_impersonation = custom_settings.discord_use_bot_impersonation ~= false
	DiscordIntegration.send_chat = custom_settings.discord_send_chat ~= false
	DiscordIntegration.send_join_leave = custom_settings.discord_send_join_leave ~= false
	DiscordIntegration.send_server_status = custom_settings.discord_send_server_status ~= false

	if (not IsWebhookConfigured()) then
		Console.Error("Discord Webhook is not configured. Set 'discord_webhook_id' and 'discord_webhook_token' under [custom_settings] in the server Config.toml")
		return
	end

	-- Output Success
	Console.Log("Loaded Discord Integration successfully.")
end)

-- Breaks Discord links (discord.gg/x, discord.com/invite/x) with a zero-width space, so they don't render an invite card
local function BreakDiscordInvites(text)
	return (text:gsub("([Dd][Ii][Ss][Cc][Oo][Rr][Dd]%a*%.)(%a+/)", "%1\u{200B}%2"))
end

-- Escapes Discord markdown, so names show exactly as they are
local function EscapeMarkdown(text)
	return (text:gsub("[\\*_~`|>#%-%[<]", "\\%0"))
end

-- Discord rejects webhook messages with a username containing "discord" or "clyde"
local function IsValidWebhookUsername(username)
	local lower_username = username:lower()
	return not lower_username:find("discord", 1, true) and not lower_username:find("clyde", 1, true)
end

-- Posts to the Webhook, does nothing if it isn't configured (already warned on Load)
local function PostToWebhook(data)
	if (not IsWebhookConfigured()) then return end

	-- Never pings anyone
	data.allowed_mentions = { parse = {} }

	HTTP.RequestAsync(
		"https://discord.com",
		"/api/webhooks/" .. DiscordIntegration.webhook_id .. "/" .. DiscordIntegration.webhook_token,
		HTTPMethod.POST,
		JSON.stringify(data),
		"application/json",
		false,
		{},
		function(status, response)
			if (status >= 200 and status <= 299) then return end

			-- Status 0 means the request didn't get a response
			if (status == 0) then
				Console.Warn("Failed to send a message to Discord: could not reach discord.com")
			else
				Console.Warn("Discord refused a message (status " .. status .. "): " .. response)
			end
		end
	)
end

---@class DiscordWebhookEmbedField
---@field name string
---@field value string
---@field inline? boolean  Shows it side by side with other inline fields

---@class DiscordWebhookEmbed
---@field title? string
---@field description? string  Supports Discord markdown
---@field url? string  Link opened when clicking the title
---@field color? integer  Side bar color, e.g. 0x00FF00
---@field timestamp? string  ISO 8601 date, e.g. "2026-12-22T21:16:00Z"
---@field author? { name: string, url?: string, icon_url?: string }
---@field footer? { text: string, icon_url?: string }
---@field image? { url: string }  Large image at the bottom
---@field thumbnail? { url: string }  Small image at the top right
---@field fields? DiscordWebhookEmbedField[]  Up to 25

---Sends messages to the Discord channel configured in the discord package (server only)
---@class DiscordWebhook
DiscordWebhook = {}

---Sends a message to Discord
---@param message string  Supports Discord markdown, mentions never ping
function DiscordWebhook.SendMessage(message)
	PostToWebhook({ content = BreakDiscordInvites(message), flags = 4 })
end

---Sends a message to Discord with a custom username and avatar
---@param message string  Supports Discord markdown, mentions never ping
---@param username string  If it contains "discord" or "clyde" (not allowed by Discord), it's sent as "**username**: message" instead
---@param avatar_url? string|false  Uses the Webhook avatar when not set
function DiscordWebhook.SendMessageAs(message, username, avatar_url)
	if (not IsValidWebhookUsername(username)) then
		DiscordWebhook.SendMessage("**" .. EscapeMarkdown(username) .. "**: " .. message)
		return
	end

	PostToWebhook({ content = BreakDiscordInvites(message), username = username, avatar_url = avatar_url or nil, flags = 4 })
end

---Sends an embed to Discord
---@param embed DiscordWebhookEmbed
function DiscordWebhook.SendEmbed(embed)
	-- Without flags = 4 as it would hide the embed
	PostToWebhook({ embeds = { embed } })
end

Package.Export("DiscordWebhook", DiscordWebhook)

local function SendServerStatus(message)
	if (not DiscordIntegration.send_server_status) then return end

	DiscordWebhook.SendMessage(message)
end

Server.Subscribe("Start", function()
	SendServerStatus("Server started!")
end)

Server.Subscribe("Stop", function()
	is_shutting_down = true
	SendServerStatus("Server stopped!")
end)

-- Triggered right before Restart when the map changes
Server.Subscribe("ChangeMap", function(old_map, new_map)
	is_shutting_down = true
	SendServerStatus("Changing map to `" .. new_map .. "`...")
end)

Server.Subscribe("Restart", function()
	-- Already announced by ChangeMap
	if (is_shutting_down) then return end

	is_shutting_down = true
	SendServerStatus("Server restarting...")
end)

-- Events intercept to print on Discord
Chat.Subscribe("PlayerSubmit", function(text, player)
	if (not DiscordIntegration.send_chat) then return end

	-- If using impersonation, then gets player avatar
	if (DiscordIntegration.use_bot_impersonation) then
		local chat_cache = player:GetValue("discord::profile")

		if (chat_cache ~= nil) then
			DiscordWebhook.SendMessageAs(text, player:GetName(), chat_cache)
			return
		end

		-- Request to get the profile data
		HTTP.RequestAsync("https://steamcommunity.com", '/profiles/' .. player:GetSteamID() .. '/?xml=1', HTTPMethod.GET, "", "application/json", false, {}, function(status, content)
			-- Checks if profile is public and was able to get the avatar
			if (status == 200) then
				-- Get avatar url
				local avatar_url = content:match("<avatarFull><!%[CDATA%[(.-)%]%]></avatarFull>")
				DiscordWebhook.SendMessageAs(text, player:GetName(), avatar_url)

				-- Cache avatar url
				player:SetValue("discord::profile", avatar_url)
			else
				-- Sends without avatar
				DiscordWebhook.SendMessageAs(text, player:GetName())

				player:SetValue("discord::profile", false)
			end
		end)
	-- Otherwise just sends the message
	else
		DiscordWebhook.SendMessage("**" .. EscapeMarkdown(player:GetName()) .. "**: " .. text)
	end
end)

Player.Subscribe("Spawn", function(player)
	if (not DiscordIntegration.send_join_leave) then return end

	DiscordWebhook.SendMessage(EscapeMarkdown(player:GetName()) .. " has joined the server")
end)

Player.Subscribe("Destroy", function(player)
	if (not DiscordIntegration.send_join_leave or is_shutting_down) then return end

	DiscordWebhook.SendMessage(EscapeMarkdown(player:GetName()) .. " has left the server")
end)