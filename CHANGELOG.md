# Changelog

## Shop page update
- New shop front: the name in gold leaf on dark glass inside a walnut frame, like an old apothecary's window,
  with the trade painted above it and the guild below. Replaces the hanging sign.
- The recipe list now scrolls with the page, all the way to the end; the recipe you picked stays in view
  beside it, and the search box stays at the top. On phones the recipe opens full screen.
- No more featured stars or "Featured only" filter, and recipes with no level requirement no longer say "Any level".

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
