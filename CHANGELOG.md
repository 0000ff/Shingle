# Changelog

## 2.1.5
- A shop page can show just one crafter: set `window.SHINGLE_ONLY = "Name"` in the page (or add `?only=Name` to
  the link). The apothecary page now shows only Shadow Cabinet's list; delete that line to show every character again.

## 2.1.4
- Shop page type: IM Fell English (Caslon's ancestor, cut in the 1670s) for the title, recipe names and
  labels, with its small capitals for headings; EB Garamond for reading text. Proper curled apostrophes.

## 2.1.3
- Fixed: your guild could vanish from the shop. WoW reports "no guild" while logging out, and the addon
  took that at its word. Now a guild is only cleared when you actually leave one.

## 2.1.2
- The emblem at the top of the shop is drawn live by mathematics: a seed head at the golden angle,
  turning steadily, its seeds flowing out from the heart forever. It replaces the spinning sigil.

## 2.1.1
- New shop page design: black, a classical serif, gold links and headings, one spinning sigil at the top and a
  spinning gem by each shelf. Recipes without a price no longer repeat the house rule. It stays two columns
  down to about 700px, so it reads well snapped to half a screen.
- The default house rule is now just "Free with your mats unless specified." (the longer wording is shortened
  on the next login).
- `next/` is a separate working copy of the shop page for trying out changes without touching the live one.

## 2.1.0
- `!r` replies: type `!r` in any chat box and shift-click one of your recipes, and it becomes a rundown of the
  materials, your price, any cooldown and a link to the recipe in your shop, ready to send with Enter.
- New **Shop link** box in the window, used by those replies.

## 2.0.1
- A shop can have its own short address, such as `…/Shingle/apothecary/`, with a title and description that
  show when the link is posted in Discord. The shop page's style and script moved to `docs/shop.css` and
  `docs/shop.js` so such pages share them.

## 2.0.0
Shingle is now one thing: your crafting shop on the web.
- The addon is one window: shop name, house rule, note, which professions to show, and a price for any
  recipe. Recipes are listed under the game's own categories.
- Removed: Discord posts and "Copy for Discord", whisper auto-replies (!craft), guild sign sharing, tooltip
  lines, cooldown timers, role headings, featured ticks, public prices and guild-only marks.
- One house rule and one price per recipe. Your 1.x settings are converted on the next login: the guild rule
  and guild price are kept (or the public ones, where no guild one was set).
- Recipes with a cooldown now say so on the shop page, under the recipe's name ("2 day cooldown").
- Shop page: a gilded-glass shop front; the recipe list scrolls with the page while the recipe you picked
  stays in view; no "Any level" line.
- Companion: publishes only the web shop. It keeps your token and shop link from 1.x and forgets the
  Discord channels. Messages it posted to Discord earlier are left as they are.

## 1.6.0
- Shop page: a hand-drawn shop sign (wrought-iron bracket, chains, carved board with gold inlay, an alembic
  medallion with laurel, scrollwork, and two little bottles that sway); the guild shows as <Guild>.
- Cooldowns are no longer shown, on the page or on the Discord sign.
- Companion (Windows): set up once, then it runs with no window and starts with Windows, so the shop updates
  whenever WoW saves. A new version takes over from the old one by itself. --stop and --uninstall to stop it.

## 1.5.0
- Shop page redesigned as an apothecary: the shop's name on a hanging sign, the house rule on a brass plaque,
  cooldown pills, drawers for categories, and each recipe shown as an inked parchment label (ingredients list,
  price or a wax-sealed house rule). Level, race and class are no longer shown.
- New "Shop name" on the My sign page (empty: "<name>'s Apothecary", or "Workshop" without Alchemy).

## 1.4.2
- Shop page: a proper game window (title bar and skill bar, Filter menu, folding categories, profession tabs),
  icons framed in their quality colour, item tooltips on hover, prices drawn as coins; no order message.
- House rule now reads "Free with your mats unless specified. Guild sourced recipes will always be free."
  (signs on the old default switch over); rule boxes take up to 160 letters.
- Companion: a token that can't create gists is explained in plain words (GitHub answers "404 Not Found"), checked
  when pasted, and can be replaced on the spot; --setup replaces the web shop's token instead of adding a second shop.

## 1.4.1
- The web shop shows guild prices and guild-only recipes (it's for guildmates). Shops set up with 1.4.0 switch over.

## 1.4.0
- Web shop: a page like the profession window (docs/index.html, for GitHub Pages) showing every recipe with its
  level, effects, materials, price and live cooldowns. The companion publishes the data to a GitHub gist.
- The Discord sign links to the shop instead of listing recipes (set "listing": "full" to keep the list).
- Ticked recipes are now "featured": starred and filterable in the shop.
- The addon reads details for every recipe of a shown profession, not only ticked ones.

## 1.3.0
- Discord headings now follow the profession window: same categories (Elixirs, Potions, Draughts, ...) in the same order.
  The role-based headings are still there: Settings > "List recipes by what they do".
- Each recipe shows the level it needs, as a tag at the start of its line.

## 1.2.0
- Discord listing rebuilt to be scanned: one card per heading (Tanking & survival, Physical damage, Spellcasting,
  Healing & mana, Resistances, Utility, Offensive, Food & drink, Bandages, Transmutes, Crafting reagents, Other),
  two short lines per recipe: name, short effect, price (only when set), and its materials.
- Headings are worked out from each item's effect; right-click a recipe in game to choose another.
- New signs start with the house rule "Free with your mats unless specified".
- Fixed: reagents weren't being read on Forever; "1 |4hour:hrs;" grammar codes in effects; a retry loop on items
  whose tooltips have nothing to keep.

## 1.1.0
- Tick **Post** on a recipe to give it its own Discord card: in-game icon, effects, reagents, price and cooldown.
- Profession on/off toggle moved to the top of the list, with a count of posted recipes.
- Reagents and item effects are read from the game; the companion splits long signs over several messages.

## 1.0.0
- First release: recipe and cooldown scanning, guild and public prices, `!craft` answers with one-click send,
  guild sign sharing and tooltips, Copy for Discord, and the Discord companion app.
