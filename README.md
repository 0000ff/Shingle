# Shingle

**Hang out your crafting sign.** Shingle shows what you can craft, what you charge and when your transmutes are ready. Your guild can see it in game and on Discord, and it keeps itself up to date.

Built for **World of Warcraft: Forever**.

## What it does

- **Your sign, read automatically.** Open each profession once and Shingle records your recipes, skill levels and cooldown recipes, such as transmutes and Mooncloth. It does this for every character.
- **You choose what's on show.** Turn whole professions on or off, so you can show Alchemy and leave out Cooking. Then tick **Post** on the recipes you want on Discord. They're listed under headings with what each does, its materials, and your price if you set one. Effects and reagents come from your game client, so they match Forever's changed recipes.
- **Prices, kept light.** Write one *house rule* per audience, such as *"Your mats, free for guildies"* or *"Your mats + tip"*. Then price only what you actually sell. Each recipe can have a **guild price** and a **public price**, say whether it's **your mats** or **mats included**, and be marked **guild only**.
- **Live cooldowns.** Every transmute and other cooldown recipe is tracked, with when it's ready.
- **Answers `!craft` questions.** When someone whispers you `!craft flask`, Shingle writes the answer, using the guild price for guildmates and the public price for everyone else, and shows it on a small card. **One click on Send** posts it. `!craft` alone gives a summary, and `!craft cd` lists your cooldowns.
- **Guild signs.** Guildmates who also run Shingle swap signs through hidden addon messages. Search *"Who can make..."* in the Guild signs tab, and item tooltips show who in your guild crafts that item.
- **Discord.** *Copy for Discord* gives text to paste into any channel. For a post that **updates itself**, use the Shingle companion app (below). Cooldowns use Discord's live countdowns (`ready in 3 hours`), which tick down in the channel even while you're offline.

## Using it

`/shingle` opens the window. It's also in the addon compartment, and there's a **Shingle** button on the profession window.

| Command | |
|---|---|
| `/shingle` | open or close the window |
| `/shingle guild` | guildmates' signs |
| `/shingle post` | post a one-line advert of your sign to guild chat (you click Send) |
| `/shingle ask flask` | preview what someone gets for `!craft flask` |
| `/shingle cd` | your cooldowns |
| `/shingle save` | save now so the companion updates Discord (reloads UI) |

**Prices** are free text. A plain number is gold, so `15` becomes `15g`, and words like `free`, `tip` or `2g + mats` work too. If you leave a guild price empty, guildmates see your public price.

### Why do I have to click Send?

WoW: Forever doesn't let addons send chat messages by themselves. Shingle prepares the reply, and your click sends it (as `/r` or `/g`). If someone else whispered you in the meantime, the button changes to **Open in chat** so the reply can't go to the wrong person.

## The Discord companion

Addons can't reach the internet. WoW saves addon data to disk when you log out or `/reload`, so the companion is a small program that watches that file. It keeps **one Discord message per character** up to date by editing it in place, so the post never piles up.

1. **Make a webhook.** In Discord, go to *Server Settings › Integrations › Webhooks › New Webhook*, pick the channel and click *Copy Webhook URL*. You need the *Manage Webhooks* permission, or an officer can make one for you.
2. **Run the companion.** Use `shingle-companion-windows-amd64.exe` on Windows or the `darwin` build on a Mac. It finds WoW: Forever by itself, then asks for the webhook URL and who reads that channel:
   - **My guild:** shows guild prices and guild-only recipes. Optionally it also posts **every guildmate's sign** who runs Shingle, as a guild crafting directory.
   - **Everyone:** shows public prices only, and hides guild-only recipes.

   You can add more channels, for example one guild channel and one public trade channel.
3. **Let it run in the background.** At the end of setup on Windows, it offers to run with no window and start with Windows. Say yes, and from then on your shop and post update whenever WoW saves (when you log out, or click **Save for Discord**) without you doing anything. Double-click it again to change settings; run it with `--uninstall` to stop it for good. What it does is written to `companion.log` next to its settings.

Each sign starts with a header card: your class colour and icon, your house rule (new signs start with *"Free with your mats unless specified"*), your professions and live cooldown countdowns. Then comes one card per category, matching your profession window's categories (Elixirs, Potions, Draughts and so on) in the same order. You can switch to headings by role (Tanking, Spellcasting...) in Settings. Each card lists the recipes you ticked **Post** in two short lines: the level it needs, the name (linked to Wowhead), a short effect and a price if you set one, then the materials it takes. Long signs run over several messages, which are all edited in place.

Options: `--setup` adds another channel, `--preview` prints what would be posted, `--once` updates once and exits, and `--remove` deletes everything it posted. Settings are kept in `%APPDATA%\Shingle\config.json` (Windows) or `~/Library/Application Support/Shingle/config.json` (Mac). If you'd rather keep them next to the program, put a `shingle-companion.json` there.

> Windows may warn that the app is unrecognised, because it isn't code-signed. Choose *More info › Run anyway*, or build it yourself from `companion/` with `go build`.

## The web shop

The web shop is a page that works like your profession window. It has your professions as tabs and the categories in the game's order, and you can search by name, effect or material. Click a recipe to see its icon, level, what it does, the materials it takes, your price and any cooldown. It works on phones too. The page lives on GitHub Pages and reads your data from a GitHub gist that the companion keeps up to date.

**One-time setup:**

1. **Put the page on GitHub.** Make a public repository named `Shingle` and upload this project, or at least the `docs` folder. Then go to *Settings › Pages*, choose **Deploy from a branch**, then branch **main** and folder **/docs**, and save. Your page will be at `https://<your-name>.github.io/Shingle/`.
2. **Make a token that can only write gists.** Go to *GitHub › Settings › Developer settings › Personal access tokens › Tokens (classic) › Generate new token (classic)*. Tick only **gist**, pick an expiry, and generate it.
3. **Run the companion.** It offers to set up the web shop the first time; or run it with `--setup` and choose **2**. Paste the token and accept the suggested page address. On the next save it publishes your shop and prints your link, for example `https://<your-name>.github.io/Shingle/?shop=<code>`. Your Discord sign then links to it.

The shop is for your guildmates, so it shows **guild prices** and guild-only recipes (marked 🔒). Where a recipe has no guild price, the public price is shown. The gist is unlisted, so only people with the link find it, but anyone with the link can see those prices: share it with your guild, not in trade chat. Price and recipe changes appear a minute or two after you save, while cooldown timers count down in the visitor's browser. To link someone to a single recipe, copy the address after clicking it, for example `…?shop=<code>#Alchemy/17635`.

## Privacy

- In game and on Discord, guild prices and guild-only recipes only go to your guild; public Discord posts never include them. The web shop does show them, to anyone you give its link, so keep that link within the guild.
- Guild sharing uses hidden addon messages on your guild channel, and nothing appears in chat. You can turn it off in Settings.
- Turn off **Show this sign** for any character to keep it off Discord, out of answers and away from guildmates.
- The companion only talks to the Discord webhooks and GitHub account you give it, and to Wowhead to look up icon names.

## For developers

- The addon is plain Lua with no libraries. `tests/` runs its logic against WoW API stubs: `lua5.1 tests/test_logic.lua && lua5.1 tests/test_smoke.lua`.
- The companion is Go with no dependencies: `cd companion && go test ./... && go build`.
- Saved data format: see the top of `Data.lua`. The companion reads the same `ShingleDB`.
