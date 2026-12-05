# Shingle

**Your crafting shop on the web.** Shingle puts every recipe you know on a web page your guild can browse: what each one does, the materials it takes, any cooldown, and your price if you set one. It keeps itself up to date while you play.

Built for **World of Warcraft: Forever**.

## How it works

1. **The addon reads your professions.** Open each profession once and Shingle records your recipes, with their categories, materials and cooldowns, straight from the game.
2. **You set what's on show.** In the Shingle window (`/shingle`, the addon compartment, or the **Shingle** button on the profession window) you give the shop a name, a house rule and an optional note. You can hide whole professions and put a price on any recipe you charge for.
3. **The companion publishes it.** WoW saves addon data when you log out or reload. The Shingle companion, a small program on your PC, notices that save and updates your web shop. On Windows it runs in the background and starts with Windows, so you never have to think about it.

## The window

- **Shop name**: the heading of your shop. Leave it empty for *"&lt;your name&gt;'s Apothecary"* (or *Workshop* if you're not an alchemist).
- **House rule**: shown under the name and on every recipe without a price, e.g. *"Free with your mats unless specified."*
- **Note**: anything else, e.g. *"Online most evenings."* Optional.
- **Show in the shop**: untick to leave a profession out. Gathering professions never appear.
- **Price**: free text. A plain number is gold (`15` shows as 15g), and words like `free`, `tip` or `2g + mats` work too. Leave it empty and your house rule applies. Tick **Mats incl.** when the price includes the materials.
- **Shop link**: your shop's address, added to `!r` replies (below). Optional.
- **Update shop now**: reloads your UI so WoW saves, and the companion publishes straight away instead of waiting until you log out.

If you have more than one character with Shingle, each can be in the shop. Untick **List this character** on any you'd rather leave out.

## Answering "what does it take?"

Type `!r` in any chat box (a whisper, guild chat, anywhere) and shift-click one of your recipes or the item it makes. The box turns into a rundown, which you can read and then send with Enter:

> [Flask of the Titans]: 30 Gromsblood, 10 Stonescale Oil, 1 Black Lotus (15g, mats included) 0000ff.github.io/Shingle/apothecary/#Alchemy/17635

It lists the materials, your price if you've set one, any cooldown, and a link straight to the recipe in your shop if you've filled in **Shop link**. You always send it yourself: Forever doesn't let addons send chat on their own.

## Setting up the web shop

You need a free GitHub account. This is a one-time setup.

1. **Put the page on GitHub.** Make a public repository named `Shingle` and upload this project, or at least the `docs` folder. Go to *Settings › Pages*, choose **Deploy from a branch**, then branch **main** and folder **/docs**, and save. Your page will be at `https://<your-name>.github.io/Shingle/`.
2. **Make a token that can only write gists.** Go to *GitHub › Settings › Developer settings › Personal access tokens › Tokens (classic) › Generate new token (classic)*. Tick only **gist**, pick a long expiry, and generate it.
3. **Run the companion.** Use `shingle-companion-windows-amd64.exe` on Windows or the `darwin` build on a Mac. It finds WoW: Forever by itself, asks for the token and suggests your page's address. On the next save it publishes your shop and prints your link, for example `https://<your-name>.github.io/Shingle/?shop=<code>`.
4. **Let it run in the background** (Windows). Say yes when it offers, and from then on your shop updates whenever WoW saves. Double-click it again to change settings, or run it with `--uninstall` to stop it for good. What it does is written to `companion.log` next to its settings.

Other options: `--setup` gives it a new token, `--once` updates once and exits, and `--export-shop file.json` writes the shop's data to a file. Settings are kept in `%APPDATA%\Shingle\config.json` (Windows) or `~/Library/Application Support/Shingle/config.json` (Mac).

> Windows may warn that the app is unrecognised, because it isn't code-signed. Choose *More info › Run anyway*, or build it yourself from `companion/` with `go build`.

## The shop page

The page works like your profession window: your professions as tabs, the game's categories in the game's order, and a search across names, effects and materials. Pick a recipe to see its level, what it does, its cooldown, the materials it takes and its price. It works on phones too.

The page lives on GitHub Pages and reads your data from an unlisted GitHub gist. Only people with the link find it, but anyone with the link can see your prices, so share it with your guild rather than in trade chat. To link to one recipe, copy the address after clicking it, for example `…?shop=<code>#Alchemy/17635`.

**A shorter link.** Give your shop a page of its own: copy `apothecary/index.html` to a folder named for your shop (for example `my-shop/index.html`), and put your gist's code and your shop's name and description in it. Its address is then `https://<your-name>.github.io/Shingle/my-shop/`, and recipe links work there too (`…/my-shop/#Alchemy/17635`). The title and description show when the link is posted in Discord.

## Why a companion?

Addons can't reach the internet or write files of their own; WoW only lets them save data when you log out or reload. The companion is the small piece that reads that save and publishes it. It only talks to GitHub with the token you give it, and to Wowhead to look up icon names.

## For developers

- The addon is plain Lua with no libraries. `lua5.1 tests/test_smoke.lua` runs it against WoW API stubs.
- The companion is Go with no dependencies: `cd companion && go test ./... && go build`.
- The saved data format is at the top of `Data.lua`. Saves from Shingle 1.x are converted on the next login.
