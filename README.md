# Discord

Connect your nanos world server to a Discord channel through a Webhook. Chat messages, joins and leaves are mirrored to Discord in real time, and you can send your own messages from any package.


## Features

- Relays in-game chat to Discord
- Shows each player's name and **Steam avatar** on their messages
- Posts when players join or leave
- Posts when the server starts, stops, restarts or changes map
- Each type of message can be turned off
- Warns in the server console when Discord refuses a message
- Exported functions to send messages and embeds from any package
- Mentions (`@everyone`, roles, users) are blocked, so players can't ping your server


## Setup

**1.** In Discord, open your channel settings → **Integrations** → **Webhooks** → **New Webhook**, then click **Copy Webhook URL** ([how to create a Webhook](https://support.discord.com/hc/en-us/articles/228383668-Intro-to-Webhooks)).

**2.** The URL looks like this:

```
https://discord.com/api/webhooks/<discord_webhook_id>/<discord_webhook_token>
```

**3.** Set the ID and token in the server `Config.toml`:

```toml
[custom_settings]
    discord_webhook_id =    "123456789012345678"
    discord_webhook_token = "abcDEF..."
```

Or pass them through the command line every time you start the server:

```bash
./NanosWorldServer.exe --custom_settings "discord_webhook_id='123456789012345678', discord_webhook_token='abcDEF...'"
```

**4.** Load the package:

```toml
[game]
    packages = [
        "discord",
    ]
```


## Settings

All of them go under `[custom_settings]` in the server `Config.toml`.

| Setting | Default | Description |
|---|---|---|
| `discord_webhook_id` | | Your Webhook ID |
| `discord_webhook_token` | | Your Webhook token |
| `discord_use_bot_impersonation` | `true` | Posts chat messages with the player's name and Steam avatar. When `false`, messages are posted as `**Player**: message` |
| `discord_send_chat` | `true` | Posts chat messages |
| `discord_send_join_leave` | `true` | Posts when players join or leave |
| `discord_send_server_status` | `true` | Posts when the server starts, stops, restarts or changes map |


## Sending your own messages

The package exports `DiscordWebhook`, which any package can use on the server side. Add `discord` to the `packages_requirements` of your `Package.toml`, so it always loads before yours:

```toml
packages_requirements = [
    "discord",
]
```

```lua
-- Simple message
DiscordWebhook.SendMessage("A new round has started!")

-- Message with a custom username and avatar (the avatar is optional)
DiscordWebhook.SendMessageAs("The zombies are coming!", "Server Bot", "https://example.com/avatar.png")

-- Embed
DiscordWebhook.SendEmbed({
	title = "Round over",
	description = "Humans won",
	color = 0x00FF00
})
```

`SendEmbed` accepts any field of the [Discord embed format](https://docs.discord.com/developers/resources/message#embed-object).

Discord doesn't allow `discord` or `clyde` in a Webhook username, so `SendMessageAs` posts those as `**Username**: message` instead.

Example: announce kills on Discord:

```lua
Character.Subscribe("Death", function(character, last_damage_taken, last_bone_damaged, damage_type_reason, hit_from_direction, instigator)
	local victim = character:GetPlayer()
	if (victim and instigator) then
		DiscordWebhook.SendMessage(instigator:GetName() .. " killed " .. victim:GetName())
	end
end)
```
