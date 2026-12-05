// Shingle shop page: draws a crafter's shop from its shingle.json (a GitHub gist).
"use strict";
// Shingle shop: draws a crafter's shop from the data the Shingle companion
// app publishes (shingle.json in a GitHub gist). Open with ?shop=<gist id>,
// or ?data=<url of a shingle.json> for testing.

// Shop data comes from whoever shared the link, so anything put in a URL or
// attribute is checked first: icon names are plain words, links are https.
const ICON = (name, size) => "https://wow.zamimg.com/images/wow/icons/" + (size || "large") + "/" +
  (/^[a-z0-9_-]+$/i.test(name || "") ? name.toLowerCase() : "inv_misc_questionmark") + ".jpg";

const state = { shop: null, text: "", char: 0, prof: 0, recipe: null, query: "", pricedOnly: false, closed: {} };
const app = document.getElementById("app");
const tip = document.getElementById("tip");

function linkBase() {
  const b = state.shop && state.shop.linkBase;
  return typeof b === "string" && /^https:\/\/[^\s"'<>]+$/.test(b) ? b.replace(/\/?$/, "/") : null;
}
function esc(s) {
  return String(s == null ? "" : s).replace(/[&<>"']/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
}
function now() { return Math.floor(Date.now() / 1000); }
function untilText(ready) {
  const s = ready - now();
  if (s <= 0) return "Ready";
  const d = Math.floor(s / 86400), h = Math.floor((s % 86400) / 3600), m = Math.ceil((s % 3600) / 60);
  if (d > 0) return "Ready in " + d + "d " + h + "h";
  if (h > 0) return "Ready in " + h + "h " + (m === 60 ? 0 : m) + "m";
  return "Ready in " + Math.max(1, m) + "m";
}
function agoText(t) {
  const s = now() - t;
  if (s < 90) return "just now";
  if (s < 3600) return Math.round(s / 60) + " minutes ago";
  if (s < 86400 * 2) return Math.round(s / 3600) + " hours ago";
  return Math.round(s / 86400) + " days ago";
}
function qn(quality) { return quality >= 0 && quality <= 5 ? quality : 1; }
function icon(name, size, quality, extra) {
  return '<span class="icon ' + size + " qf" + qn(quality) + '" aria-hidden="true"' + (extra || "") +
    ' style="background-image:url(\'' + ICON(name, size === "s" ? "medium" : "large") + '\')"></span>';
}
function coins(text) {
  const t = String(text || "").trim();
  if (!/^(\d+(\.\d+)?\s*[gsc]\s*)+$/i.test(t)) return null;
  return '<span class="coins">' + t.match(/\d+(\.\d+)?\s*[gsc]/gi).map(p => {
    const m = /^(\d+(?:\.\d+)?)\s*([gsc])$/i.exec(p.trim());
    return '<span class="coin ' + m[2].toLowerCase() + '">' + esc(m[1]) + "</span>";
  }).join("") + "</span>";
}
// the gilt corner ornaments on the shop front's glass
const CORNER = '<svg class="corner %" viewBox="0 0 44 44" aria-hidden="true"><g fill="none" stroke="#d2ac62" stroke-width="1" stroke-linecap="round">' +
  '<path d="M2 30 C 2 14 14 2 30 2"/><path d="M9 26 C 9 16 16 9 26 9" opacity=".7"/><path d="M30 2 C 36 2 40 5 40 9 C 40 12 37 13 35 11"/>' +
  '<path d="M2 30 C 2 36 5 40 9 40 C 12 40 13 37 11 35"/></g><circle cx="16" cy="16" r="1.8" fill="#e9c97f"/></svg>';
const FLOURISH = '<svg class="flourish" viewBox="0 0 420 18" aria-hidden="true"><g fill="none" stroke="#d2ac62" stroke-width="1.1" stroke-linecap="round">' +
  '<path d="M10 9 H170"/><path d="M250 9 H410"/>' +
  '<path d="M170 9 C 180 9 186 3 194 3 C 201 3 204 9 210 9 C 216 9 219 15 226 15 C 234 15 240 9 250 9"/>' +
  '<path d="M170 9 C 180 9 186 15 194 15 C 201 15 204 9 210 9 C 216 9 219 3 226 3 C 234 3 240 9 250 9"/></g>' +
  '<circle cx="210" cy="9" r="2.2" fill="#e9c97f"/><circle cx="6" cy="9" r="1.6" fill="#d2ac62"/><circle cx="414" cy="9" r="1.6" fill="#d2ac62"/></svg>';
// what the shop sells, painted small above the name
const TRADES = {
  Alchemy: "Elixirs, Potions & Transmutations", Blacksmithing: "Arms, Armour & Ironwork", Leatherworking: "Leather, Mail & Armour Kits",
  Tailoring: "Cloth, Bags & Fine Tailoring", Enchanting: "Enchantments, Wands & Rods", Engineering: "Gadgets, Explosives & Contraptions",
  Jewelcrafting: "Gems, Rings & Settings", Inscription: "Glyphs, Scrolls & Inks", Cooking: "Fine Fare & Feasts",
};
// shrink the shop's name until it fits on the glass
function fitName() {
  const h = document.querySelector(".front h1");
  if (!h) return;
  const glass = h.closest(".glass"), cs = getComputedStyle(glass);
  const room = glass.clientWidth - parseFloat(cs.paddingLeft) - parseFloat(cs.paddingRight);
  h.style.fontSize = "";
  let size = parseFloat(getComputedStyle(h).fontSize);
  while (h.offsetWidth > room && size > 16) { size -= 1; h.style.fontSize = size + "px"; }
}
addEventListener("resize", fitName);

// the shop's name: what the crafter set, or "<name>'s Apothecary" / "Workshop"
function shopTitle(c) {
  if (c.title) return c.title;
  return c.name + ((c.professions || []).some(p => p.name === "Alchemy") ? "'s Apothecary" : "'s Workshop");
}

// ---- loading --------------------------------------------------------------
async function load() {
  const params = new URLSearchParams(location.search);
  // the shop: ?shop=<gist id>, or the one a named shop page sets (see apothecary/index.html)
  const gist = params.get("shop") || window.SHINGLE_SHOP;
  const dataUrl = params.get("data");
  if (!gist && !dataUrl) return showStatus("This is a Shingle shop page",
    "Open the link a crafter shared with you. It ends in <b>?shop=</b> followed by a code.");
  try {
    let data;
    if (dataUrl) {
      const r = await fetch(dataUrl, { cache: "no-store" });
      if (!r.ok) throw new Error("the data file answered " + r.status);
      data = await r.json();
    } else {
      const r = await fetch("https://api.github.com/gists/" + encodeURIComponent(gist), { headers: { Accept: "application/vnd.github+json" } });
      if (r.status === 404) return showStatus("This shop isn't open", "GitHub has no shop under that link. Check the link with the crafter who shared it.");
      if (r.status === 403 || r.status === 429) return showStatus("Too many visits for a moment",
        "GitHub limits how often one connection can load shops. Try again in a few minutes.");
      if (!r.ok) throw new Error("GitHub answered " + r.status);
      const g = await r.json();
      const f = g.files && g.files["shingle.json"];
      if (!f) return showStatus("This shop isn't open", "That link is a GitHub gist, but not a Shingle shop.");
      data = f.truncated ? await (await fetch(f.raw_url)).json() : JSON.parse(f.content);
    }
    if (!data || !Array.isArray(data.characters) || data.characters.length === 0)
      return showStatus("The shop is empty", "The crafter hasn't published any recipes yet.");
    const text = JSON.stringify(data);
    if (text === state.text) return;
    state.text = text;
    const first = !state.shop;
    state.shop = data;
    if (first) restoreFromHash();
    render();
    // a link to one recipe: on a phone, open its label straight away
    if (first && state.recipe && findRecipe(state.recipe) && matchMedia("(max-width: 760px)").matches) {
      document.getElementById("cabinet").classList.add("open");
      document.documentElement.classList.add("sheet");
    }
  } catch (err) {
    if (!state.shop) showStatus("The shop didn't load", "Couldn't reach the shop's data (" + esc(err.message) + "). Check your connection and reload the page.");
  }
}
function showStatus(title, body) {
  app.innerHTML = '<div class="status"><img class="bottle" alt="" src="' + ICON("inv_potion_93") + '"><h1>' + esc(title) + "</h1><p>" + body + "</p></div>";
  document.title = title;
}

function restoreFromHash() {
  const m = decodeURIComponent(location.hash.slice(1)).split("/");
  const chars = state.shop.characters;
  if (m[2]) { const ci = chars.findIndex(c => c.name === m[2]); if (ci >= 0) state.char = ci; }
  const c = chars[state.char];
  if (m[0]) { const pi = c.professions.findIndex(p => p.name === m[0]); if (pi >= 0) state.prof = pi; }
  if (m[1]) state.recipe = Number(m[1]) || null;
}
function saveHash() {
  const c = currentChar(), p = currentProf();
  const parts = [p ? p.name : "", state.recipe || ""];
  if (state.shop.characters.length > 1) parts.push(c.name);
  history.replaceState(null, "", "#" + parts.map(encodeURIComponent).join("/"));
}
function currentChar() { return state.shop.characters[state.char] || state.shop.characters[0]; }
function currentProf() { const c = currentChar(); return c.professions[state.prof] || c.professions[0]; }
function item(id) { return (state.shop.items || {})[id] || { name: "Item " + id, quality: 1 }; }
function allRecipes(p) { return (p && p.categories || []).flatMap(cat => cat.recipes); }
function findRecipe(id) { return allRecipes(currentProf()).find(r => r.id === id) || null; }
function matches(r) {
  if (state.pricedOnly && !r.price) return false;
  const words = state.query.toLowerCase().split(/\s+/).filter(Boolean);
  if (!words.length) return true;
  const hay = [r.name, r.short || "", (r.effect || []).join(" "), (r.reagents || []).map(x => item(x.item).name).join(" ")].join(" ").toLowerCase();
  return words.every(w => hay.includes(w));
}

// ---- drawing ----------------------------------------------------------------
function render() {
  const shop = state.shop, c = currentChar(), p = currentProf();
  const title = shopTitle(c);
  document.title = title;
  const charPick = shop.characters.length > 1
    ? '<label><span class="visually-hidden">Crafter</span><select id="charPick">' +
      shop.characters.map((x, i) => '<option value="' + i + '"' + (i === state.char ? " selected" : "") + ">" + esc(x.name) + "</option>").join("") +
      "</select></label>" : "";
  const crafter = title.indexOf(c.name) === 0 ? "" : "Kept by <span>" + esc(c.name) + "</span>";
  const guild = c.guild ? "&lt;" + esc(c.guild) + "&gt;" : "";
  const byline = [crafter, guild].filter(Boolean).join(" ");
  const skill = p && p.skill ? Math.min(100, Math.round(100 * p.skill / (p.max || p.skill))) : 0;
  const tabs = c.professions.map((x, i) =>
    '<button class="tab" role="tab" data-prof="' + i + '" aria-selected="' + (x === p) + '">' + icon(x.icon, "s", 1) +
    '<span class="t">' + esc(x.name) + "<small>" + (x.skill ? Number(x.skill) + (x.max ? " / " + Number(x.max) : "") : "") + "</small></span></button>").join("");

  // "Shadow Cabinet's Apothecary": the owner in script above, the trade in gold capitals
  const split = /^(.+?['\u2019]s)\s+(.+)$/.exec(title);
  const owner = split ? split[1] : "", name = split ? split[2] : title;
  const trade = (c.professions.map(x => TRADES[x.name]).find(Boolean)) || "";
  document.documentElement.classList.remove("sheet");

  app.innerHTML =
    '<header class="front"><div class="fascia"><div class="glass">' +
      ["tl", "tr", "bl", "br"].map(k => CORNER.replace("%", k)).join("") +
      (trade ? '<p class="trade">' + esc(trade) + "</p>" : "") +
      (owner ? '<p class="owner">' + esc(owner) + "</p>" : "") +
      '<h1 aria-label="' + esc(title) + '" data-text="' + esc(name) + '"><span>' + esc(name) + "</span></h1>" + FLOURISH +
      (byline || charPick ? '<p class="guild">' + byline + charPick + "</p>" : "") +
    "</div></div>" +
    (c.rule ? '<p class="rule">' + esc(c.rule) + "</p>" : "") +
    (c.note ? '<p class="note">' + esc(c.note) + "</p>" : "") +
    "</header>" +
    '<main class="cabinet" id="cabinet">' +
      '<div class="titlebar">' + (p ? icon(p.icon, "s", 1) : "") + "<h2>" + esc(p ? p.name : "Recipes") + "</h2>" +
        (p && p.skill ? '<div class="skill" title="Skill"><div class="bar"><div class="fill" style="width:' + skill + '%"></div><div class="val">' +
          Number(p.skill) + (p.max ? " / " + Number(p.max) : "") + "</div></div></div>" : "") +
        '<span class="count">' + allRecipes(p).length + " recipes</span></div>" +
      '<div class="body">' +
        '<section class="list" aria-label="Recipes">' +
          '<div class="tools"><label class="visually-hidden" for="search">Search recipes</label>' +
            '<input id="search" class="search" type="search" placeholder="Search recipes, effects or materials" value="' + esc(state.query) + '" autocomplete="off">' +
            '<div class="filter"><button id="filterBtn" aria-haspopup="true" aria-expanded="false"' + (state.pricedOnly ? ' class="on"' : "") + '>Filter</button>' +
              '<div class="menu" id="filterMenu" hidden>' +
                '<label><input type="checkbox" id="fPriced"' + (state.pricedOnly ? " checked" : "") + "> With a price</label>" +
              "</div></div></div>" +
          '<div class="recipes" id="recipes"></div>' +
        "</section>" +
        '<section class="detail" id="detail" aria-label="Recipe"></section>' +
      "</div>" +
      (c.professions.length > 1 ? '<nav class="tabs" role="tablist" aria-label="Professions">' + tabs + "</nav>" : "") +
    "</main>" +
    '<footer class="foot"><span>Updated ' + esc(agoText(c.updated || now())) + "</span><span>Made with Shingle, for World of Warcraft: Forever</span></footer>";
  fitName();
  if (document.fonts && document.fonts.ready) document.fonts.ready.then(fitName);
  drawList();
  drawDetail();
  wire();
}

function drawList() {
  const p = currentProf(), box = document.getElementById("recipes");
  if (!p || !p.categories || !p.categories.length) {
    box.innerHTML = '<p class="empty">No recipes listed for ' + esc(p ? p.name : "this profession") + " yet. They appear once the crafter opens it in game.</p>";
    return;
  }
  let html = "", shown = 0;
  for (const cat of p.categories) {
    const rs = cat.recipes.filter(matches);
    if (!rs.length) continue;
    shown += rs.length;
    const key = p.name + "/" + cat.name;
    const closed = state.closed[key] && !state.query;
    html += '<div class="drawer"' + (closed ? " data-closed" : "") + '>' +
      '<button class="plate" data-cat="' + esc(key) + '" aria-expanded="' + !closed + '"><span class="chev" aria-hidden="true">▼</span><span class="label">' + esc(cat.name) +
      '</span><span class="count">' + rs.length + "</span></button><ul>" + rs.map(rowHtml).join("") + "</ul></div>";
  }
  box.innerHTML = shown ? html : '<p class="empty">Nothing matches. Try a shorter word, or clear the search and filters.</p>';
}

function rowHtml(r) {
  let side = "";
  if (r.price) side += '<span class="chip price">' + (coins(r.price) || esc(r.price)) + "</span>";
  return '<li><button class="row" data-id="' + Number(r.id) + '" aria-current="' + (r.id === state.recipe) + '">' +
    icon(r.icon, "s", r.quality, ' data-tip="r:' + Number(r.id) + '"') +
    '<span class="nm q' + qn(r.quality) + '">' + esc(r.name) +
    "</span>" +
    '<span class="side">' + side + "</span></button></li>";
}

// "2 day cooldown", "23 hour cooldown"; length unknown: "Has a cooldown"
function cooldownText(sec) {
  sec = Number(sec);
  if (!(sec > 0)) return "Has a cooldown";
  const h = Math.round(sec / 3600);
  if (h >= 24 && h % 24 === 0) return h / 24 + " day cooldown";
  if (h >= 1) return h + " hour cooldown";
  return Math.max(1, Math.round(sec / 60)) + " minute cooldown";
}

function effectLines(lines, inTip) {
  return (lines || []).map(l => {
    const m = /^(Use:|Equip:|Chance on hit:)\s*(.*)$/.exec(l);
    if (m) return '<p class="use">' + esc(m[1]) + " " + esc(m[2]) + "</p>";
    if (/^".*"$/.test(l)) return '<p class="flavor">' + esc(l) + "</p>";
    if (/^Requires Level \d+$/.test(l)) return inTip ? '<p class="req">' + esc(l) + "</p>" : "";
    if (/^Requires /.test(l) || /^Classes:/.test(l)) return '<p class="req">' + esc(l) + "</p>";
    return "<p>" + esc(l) + "</p>";
  }).join("");
}

function drawDetail() {
  const box = document.getElementById("detail"), c = currentChar(), p = currentProf();
  const r = state.recipe && findRecipe(state.recipe);
  if (!r) {
    box.innerHTML = '<div class="welcome"><img alt="" src="' + ICON(p && p.icon || "trade_alchemy") + '"><h3>' + esc(p ? p.name : "Recipes") + "</h3><p>" +
      allRecipes(p).length + " recipes on these shelves. Pick one to read its label: what it does, what goes into it, and its price.</p></div>";
    return;
  }
  const lb = linkBase();
  const effects = effectLines(r.effect, false);
  const mats = (r.reagents || []).map(x => {
    const it = item(x.item);
    const name = '<span class="p' + qn(it.quality) + '">' + esc(it.name) + "</span>";
    return "<li>" + icon(it.icon, "m", it.quality, ' data-tip="i:' + Number(x.item) + '"') +
      (lb ? '<a href="' + esc(lb + "item=" + Number(x.item)) + '" target="_blank" rel="noopener" data-tip="i:' + Number(x.item) + '">' + name + "</a>" : name) +
      '<span class="dots"></span><span class="n">× ' + Number(x.qty) + "</span></li>";
  }).join("");
  const priceHtml = r.price
    ? '<div class="cost">' + (coins(r.price) || esc(r.price)) + "<small>" + (r.matsIncluded ? "Materials included" : "Plus your materials") + "</small></div>"
    : '<div class="house"><span class="seal" aria-hidden="true">S</span><span>' + esc(c.rule || "Ask the crafter for a price.") + "</span></div>";
  const link = lb ? lb + (r.item ? "item=" + Number(r.item) : "spell=" + Number(r.id)) : null;
  box.innerHTML =
    '<button class="back" id="back">‹ Back to the shelves</button>' +
    '<article class="parch"><span class="corner tl"></span><span class="corner tr"></span><span class="corner bl"></span><span class="corner br"></span>' +
      '<div class="lhead">' + icon(r.icon, "l", r.quality, ' data-tip="r:' + Number(r.id) + '"') +
        '<div><h3 class="p' + qn(r.quality) + '">' + esc(r.name) + "</h3>" +
        (r.level || r.cooldown ? '<div class="sub">' + [r.level ? "For level " + Number(r.level) + " and up" : "",
          r.cooldown ? '<span class="cd">' + esc(cooldownText(r.cooldown)) + "</span>" : ""].filter(Boolean).join(" &nbsp; ") + "</div>" : "") + "</div></div>" +
      '<div class="rule-ink" aria-hidden="true"></div>' +
      (effects ? '<div class="effect">' + effects + "</div>" : "") +
      (mats ? '<div class="lsec"><h4>Ingredients</h4><ul class="ingredients">' + mats + "</ul></div>" : "") +
      '<div class="lsec"><h4>Price</h4><div class="terms">' + priceHtml + "</div></div>" +
      (link ? '<p class="more"><a href="' + esc(link) + '" target="_blank" rel="noopener">Read more on Wowhead</a></p>' : "") +
    "</article>";
  document.getElementById("back").onclick = closeSheet;
}

function select(id, openSheet) {
  state.recipe = id;
  document.querySelectorAll(".row").forEach(b => b.setAttribute("aria-current", String(Number(b.dataset.id) === id)));
  drawDetail();
  saveHash();
  document.getElementById("detail").scrollTop = 0;
  if (openSheet) {
    const w = document.getElementById("cabinet");
    w.classList.add("open");
    if (matchMedia("(max-width: 760px)").matches) document.documentElement.classList.add("sheet");
  }
}

function closeSheet() {
  const w = document.getElementById("cabinet");
  if (w) w.classList.remove("open");
  document.documentElement.classList.remove("sheet");
}
document.addEventListener("keydown", e => { if (e.key === "Escape" && document.documentElement.classList.contains("sheet")) closeSheet(); });

function wire() {
  const pick = document.getElementById("charPick");
  if (pick) pick.onchange = () => { state.char = Number(pick.value); state.prof = 0; state.recipe = null; render(); saveHash(); };
  document.querySelectorAll(".tab").forEach(t => t.onclick = () => { state.prof = Number(t.dataset.prof); state.recipe = null; render(); saveHash(); });
  const search = document.getElementById("search");
  search.oninput = () => { state.query = search.value; drawList(); };
  const btn = document.getElementById("filterBtn"), menu = document.getElementById("filterMenu");
  btn.onclick = e => { e.stopPropagation(); menu.hidden = !menu.hidden; btn.setAttribute("aria-expanded", String(!menu.hidden)); };
  menu.onclick = e => e.stopPropagation();
  document.onclick = () => { if (!menu.hidden) { menu.hidden = true; btn.setAttribute("aria-expanded", "false"); } };
  const sync = () => { btn.classList.toggle("on", state.pricedOnly); drawList(); };
  document.getElementById("fPriced").onchange = e => { state.pricedOnly = e.target.checked; sync(); };
  const list = document.getElementById("recipes");
  list.onclick = e => {
    const plate = e.target.closest(".plate");
    if (plate) { const k = plate.dataset.cat; state.closed[k] = !state.closed[k]; drawList(); return; }
    const row = e.target.closest(".row");
    if (row) select(Number(row.dataset.id), true);
  };
  list.onkeydown = e => {
    if (e.key !== "ArrowDown" && e.key !== "ArrowUp") return;
    const rows = [...list.querySelectorAll(".row")];
    const i = rows.indexOf(document.activeElement);
    if (i < 0) return;
    e.preventDefault();
    const next = rows[Math.max(0, Math.min(rows.length - 1, i + (e.key === "ArrowDown" ? 1 : -1)))];
    next.focus();
    select(Number(next.dataset.id), false);
  };
}

function tipHtml(ref) {
  const [kind, raw] = ref.split(":"), id = Number(raw);
  if (kind === "r") {
    const r = findRecipe(id);
    if (!r) return "";
    return '<div class="tn q' + qn(r.quality) + '">' + esc(r.name) + "</div>" +
      (r.level ? '<p class="req">Requires Level ' + Number(r.level) + "</p>" : "") +
      (r.cooldown ? '<p class="dim">' + esc(cooldownText(r.cooldown)) + "</p>" : "") +
      effectLines((r.effect || []).filter(l => !/^Requires Level/.test(l)), true) +
      ((r.reagents || []).length ? '<p class="dim">Reagents: ' + r.reagents.map(x => esc(item(x.item).name) + (x.qty > 1 ? " (" + Number(x.qty) + ")" : "")).join(", ") + "</p>" : "");
  }
  const it = item(id);
  return '<div class="tn q' + qn(it.quality) + '">' + esc(it.name) + '</div><p class="dim">Crafting material</p>';
}
if (matchMedia("(hover: hover)").matches) {
  document.addEventListener("mouseover", e => {
    const el = e.target.closest && e.target.closest("[data-tip]");
    if (!el) { tip.hidden = true; return; }
    const html = tipHtml(el.dataset.tip);
    if (!html) return;
    tip.innerHTML = html;
    tip.hidden = false;
  });
  document.addEventListener("mousemove", e => {
    if (tip.hidden) return;
    const w = tip.offsetWidth, h = tip.offsetHeight;
    let x = e.clientX + 18, y = e.clientY + 18;
    if (x + w > innerWidth - 8) x = e.clientX - w - 14;
    if (y + h > innerHeight - 8) y = innerHeight - h - 8;
    tip.style.left = x + "px"; tip.style.top = y + "px";
  });
  document.addEventListener("scroll", () => { tip.hidden = true; }, true);
}

setInterval(() => { if (document.visibilityState === "visible") load(); }, 300000);

load();
