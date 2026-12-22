DiscordIntegration = {
	webhook_id = "",
	webhook_token = "",
	use_bot_impersonation = true
}

local function IsWebhookConfigured()
	local webhook_id, webhook_token = DiscordIntegration.webhook_id, DiscordIntegration.webhook_token
	return webhook_id ~= nil and webhook_id ~= "" and webhook_token ~= nil and webhook_token ~= ""
end

Package.Subscribe("Load", function()
	-- Try getting from persistent data
	local persistent_data = Package.GetPersistentData()
	DiscordIntegration.webhook_id = persistent_data.discord_webhook_id
	DiscordIntegration.webhook_token = persistent_data.discord_webhook_token

	-- Keeps the default when it was never saved
	if (persistent_data.discord_use_bot_impersonation ~= nil) then
		DiscordIntegration.use_bot_impersonation = persistent_data.discord_use_bot_impersonation
	end

	-- Try getting from custom settings (overrides persistent data)
	local server_custom_settings = Server.GetCustomSettings()
	if (server_custom_settings.discord_webhook_id) then
		DiscordIntegration.webhook_id = server_custom_settings.discord_webhook_id
		Package.SetPersistentData("discord_webhook_id", DiscordIntegration.webhook_id)
	end

	if (server_custom_settings.discord_webhook_token) then
		DiscordIntegration.webhook_token = server_custom_settings.discord_webhook_token
		Package.SetPersistentData("discord_webhook_token", DiscordIntegration.webhook_token)
	end

	if (server_custom_settings.discord_use_bot_impersonation ~= nil) then
		DiscordIntegration.use_bot_impersonation = server_custom_settings.discord_use_bot_impersonation
		Package.SetPersistentData("discord_use_bot_impersonation", DiscordIntegration.use_bot_impersonation)
	end

	-- Flushes so the file is created immediately
	Package.FlushPersistentData()

	if (not IsWebhookConfigured()) then
		Console.Error("Failed loading Discord Webhook ID or Token, please configure it properly in 'Packages/.data/discord.toml' or pass it via custom settings like --custom_settings\"discord_webhook_id='X', discord_webhook_token='Y'\"")
		return
	end

	-- Output Success
	Console.Log("Loaded Discord Integration successfully.")
end)

Server.Subscribe("Start", function()
	DiscordWebhook.SendMessage("Server started!")
end)

-- Breaks Discord links (discord.gg/x, discord.com/invite/x) with a zero-width space, so they don't render an invite card
local function BreakDiscordInvites(text)
	return (text:gsub("([Dd][Ii][Ss][Cc][Oo][Rr][Dd]%a*%.)(%a+/)", "%1\u{200B}%2"))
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
		JSON.stringify(data)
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
		DiscordWebhook.SendMessage("**" .. username .. "**: " .. message)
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

-- Events intercept to print on Discord
Chat.Subscribe("PlayerSubmit", function(text, player)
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
		DiscordWebhook.SendMessage("**" .. player:GetName() .. "**: " .. text)
	end
end)

Player.Subscribe("Spawn", function(player)
	DiscordWebhook.SendMessage(player:GetName() .. " has joined the server")
end)

Player.Subscribe("Destroy", function(player)
	DiscordWebhook.SendMessage(player:GetName() .. " has left the server")
end)