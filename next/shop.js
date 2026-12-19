// Shingle shop page: draws a crafter's shop (shingle.json from a GitHub gist).
"use strict";

// the sigil and gem live next to this script, whichever page loads it
const BASE = new URL(".", document.currentScript.src).href;

const ICON = (name, size) => "https://wow.zamimg.com/images/wow/icons/" + (size || "medium") + "/" + name + ".jpg";
const state = { shop: null, char: 0, prof: 0, recipe: null, query: "" };
const site = document.getElementById("site");
const phone = () => matchMedia("(max-width: 680px)").matches;

function esc(s) {
  return String(s == null ? "" : s).replace(/[&<>"']/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]);
}
function icon(name, size, eager) {
  const n = /^[a-z0-9_-]+$/.test(name || "") ? name : "inv_misc_questionmark";
  return '<img src="' + ICON(n, size) + '" alt=""' + (eager ? "" : ' loading="lazy"') + ">";
}
function q(n) { return n >= 0 && n <= 5 ? n : 1; }
function agoText(t) {
  const d = Math.max(0, Date.now() / 1000 - t);
  if (d < 3600) return Math.max(1, Math.round(d / 60)) + " minutes ago";
  if (d < 86400) return Math.round(d / 3600) + " hours ago";
  return Math.round(d / 86400) + " days ago";
}
function cooldownText(sec) {
  sec = Number(sec);
  if (!(sec > 0)) return "has a cooldown";
  const h = Math.round(sec / 3600);
  if (h >= 1) return h + "h cooldown";
  return Math.max(1, Math.round(sec / 60)) + "m cooldown";
}
function priceText(p) { return /^\d+(\.\d+)?g$/i.test(p) ? p.toLowerCase() : p; }
function linkBase() {
  const lb = state.shop && state.shop.linkBase;
  return typeof lb === "string" && /^https:\/\//.test(lb) ? lb : "";
}
function char() { return state.shop.characters[state.char] || state.shop.characters[0]; }
function prof() { const c = char(); return c.professions[state.prof] || c.professions[0]; }
function item(id) { return (state.shop.items || {})[id] || { name: "Item " + id, quality: 1 }; }
function recipes(p) { return (p && p.categories || []).flatMap(c => c.recipes); }
function findRecipe(id) { return recipes(prof()).find(r => r.id === id) || null; }
function matches(r) {
  const s = state.query.trim().toLowerCase();
  if (!s) return true;
  const hay = [r.name, r.short || "", (r.effect || []).join(" "), (r.reagents || []).map(x => item(x.item).name).join(" ")].join(" ").toLowerCase();
  return s.split(/\s+/).every(w => hay.includes(w));
}
function title(c) { return c.title || c.name + "'s Apothecary"; }
// a proper apostrophe for display: Cabinet’s, not Cabinet's
function curly(s) { return String(s).replace(/(\w)'(\w)/g, "$1\u2019$2"); }

async function load() {
  const params = new URLSearchParams(location.search);
  const gist = params.get("shop") || window.SHINGLE_SHOP;
  const data = params.get("data");
  if (!gist && !data) {
    site.innerHTML = '<p class="loading">This is a Shingle shop page. Open it with your shop\'s link, the one the Shingle companion gives you.</p>';
    return;
  }
  try {
    let shop;
    if (data && /^[\w.-]+\.json$/.test(data)) {
      shop = await (await fetch(data, { cache: "no-store" })).json();
    } else {
      const g = await (await fetch("https://api.github.com/gists/" + encodeURIComponent(gist), { cache: "no-store" })).json();
      const f = g.files && g.files["shingle.json"];
      if (!f) throw new Error("no shop data");
      shop = JSON.parse(f.truncated ? await (await fetch(f.raw_url)).text() : f.content);
    }
    if (!shop.characters || !shop.characters.length) throw new Error("empty shop");
    // a page can show just one crafter: window.SHINGLE_ONLY = "Name" (or ?only=Name); all of them if no match
    const only = (params.get("only") || window.SHINGLE_ONLY || "").trim().toLowerCase();
    if (only) {
      const mine = shop.characters.filter(c => String(c.name || "").toLowerCase() === only);
      if (mine.length) shop.characters = mine;
    }
    state.shop = shop;
    fromHash();
    render();
    if (state.recipe && findRecipe(state.recipe) && phone()) openSheet();
  } catch (e) {
    site.innerHTML = '<p class="loading">The cabinet won\'t open right now. Try again in a minute.</p>';
  }
}

function fromHash() {
  const [profName, id] = decodeURIComponent(location.hash.slice(1)).split("/");
  const i = char().professions.findIndex(p => p.name === profName);
  if (i >= 0) state.prof = i;
  if (id && /^\d+$/.test(id)) state.recipe = Number(id);
}
function toHash() {
  const h = prof().name + (state.recipe ? "/" + state.recipe : "");
  history.replaceState(null, "", "#" + encodeURIComponent(h).replace(/%2F/g, "/"));
}

function render() {
  const c = char(), p = prof();
  const split = /^(.+?['’]s)\s+(.+)$/.exec(title(c));
  document.title = title(c);
  site.innerHTML =
    "<header>" +
      '<canvas class="sigil" id="emblem" aria-hidden="true"></canvas>' +
      (split ? '<div class="owner">' + esc(curly(split[1])) + "</div>" : "") +
      '<h1 aria-label="' + esc(curly(title(c))) + '">' + esc(curly(split ? split[2] : title(c))) + "</h1>" +
      (c.guild ? '<div class="guild">&lt;' + esc(c.guild) + "&gt;</div>" : "") +
      (c.rule ? '<p class="rule">' + esc(c.rule) + "</p>" : "") +
      (c.note ? '<p class="note">' + esc(c.note) + "</p>" : "") +
      (state.shop.characters.length > 1 ? '<div class="who"><select id="who" aria-label="Crafter">' + state.shop.characters.map((x, i) =>
        "<option value=" + i + (i === state.char ? " selected" : "") + ">" + esc(x.name) + "</option>").join("") + "</select></div>" : "") +
    "</header>" +
    '<nav class="nav">' +
      (c.professions.length > 1 ? '<div class="trades">' + c.professions.map((x, i) =>
        '<button data-prof="' + i + '" aria-pressed="' + (x === p) + '">' + esc(x.name) + "</button>").join(' <span class="sep">|</span> ') + "</div>" : "") +
      p.categories.map((cat, i) => '<a href="#" data-cat="' + i + '">' + esc(cat.name) + "</a>").join(' <span class="sep">|</span> ') +
    "</nav>" +
    '<div class="search"><input id="q" type="search" placeholder="Search the shelves&hellip;" aria-label="Search recipes" value="' + esc(state.query) + '"></div>' +
    '<div class="cols"><div id="list"></div><aside class="side" id="side"></aside></div>' +
    "<footer>Restocked " + esc(agoText(c.updated)) + "</footer>";
  drawList();
  drawCard();
  wire();
  // the emblem, drawn live (sigil.js)
  if (window.Shingle && window.Shingle.sigil) window.Shingle.sigil(document.getElementById("emblem"));
}

function drawList() {
  const p = prof();
  const html = p.categories.map((cat, i) => {
    const rows = cat.recipes.filter(matches);
    if (!rows.length) return "";
    return '<h2 id="cat' + i + '"><img src="' + BASE + 'gem.gif" alt="">' + esc(cat.name) + "<small>" + rows.length + "</small></h2>" +
      '<table class="list">' + rows.map(r =>
        '<tr data-id="' + r.id + '"' + (r.id === state.recipe ? ' class="on"' : "") + ">" +
          '<td class="i">' + icon(r.icon) + "</td>" +
          '<td class="n"><span class="q' + q(r.quality) + '">' + esc(r.name) + "</span>" +
            (r.cooldown ? '<span class="cd">&middot; ' + esc(cooldownText(r.cooldown)) + "</span>" : "") + "</td>" +
          '<td class="lv">' + (r.level ? '<span class="sc">lv</span> ' + Number(r.level) : "") + "</td>" +
          '<td class="pr">' + (r.price ? esc(priceText(r.price)) : "") + "</td></tr>").join("") + "</table>";
  }).join("");
  document.getElementById("list").innerHTML = html || '<p class="none">Nothing on the shelves matches &ldquo;' + esc(state.query) + "&rdquo;.</p>";
}

function effectHtml(lines) {
  return (lines || []).map(l => {
    if (/^Requires Level \d+$/.test(l)) return "";
    const m = /^(Use:|Equip:|Chance on hit:)\s*(.*)$/.exec(l);
    if (m) return '<p class="use">' + esc(m[1]) + " " + esc(m[2]) + "</p>";
    if (/^".*"$/.test(l)) return '<p class="flavor">' + esc(l) + "</p>";
    if (/^Requires |^Classes:/.test(l)) return '<p class="req">' + esc(l) + "</p>";
    return "<p>" + esc(l) + "</p>";
  }).join("");
}

function drawCard() {
  const side = document.getElementById("side");
  const r = state.recipe && findRecipe(state.recipe);
  if (!r) {
    side.innerHTML = '<p class="empty">Choose a recipe to see what it does, what goes into it, and the price.</p>';
    return;
  }
  const lb = linkBase();
  const fx = effectHtml(r.effect);
  const mats = (r.reagents || []).map(x => {
    const it = item(x.item);
    const name = '<span class="q' + q(it.quality) + '">' + esc(it.name) + "</span>";
    return "<tr><td>" + icon(it.icon, "", true) + (lb ? '<a href="' + esc(lb + "item=" + Number(x.item)) + '" target="_blank" rel="noopener">' + name + "</a>" : name) +
      '</td><td class="x">&times;' + Number(x.qty) + "</td></tr>";
  }).join("");
  const sub = [r.level ? "Requires level " + Number(r.level) : "", r.cooldown ? cooldownText(r.cooldown) : ""].filter(Boolean).join(" &middot; ");
  const link = lb ? lb + (r.item ? "item=" + Number(r.item) : "spell=" + Number(r.id)) : "";
  side.innerHTML =
    '<button class="back" id="back">&larr; Back to the shelves</button>' +
    '<div class="head">' + icon(r.icon, "large", true) + "<div><h3>" + esc(r.name) + "</h3>" + (sub ? '<p class="sub">' + sub + "</p>" : "") + "</div></div>" +
    (fx ? '<div class="fx">' + fx + "</div>" : '<div class="fx"></div>') +
    (mats ? "<h4>Materials</h4><table class=\"mats\">" + mats + "</table>" : "") +
    (r.price ? '<p class="price"><b>' + esc(priceText(r.price)) + "</b><span>" + (r.matsIncluded ? "Materials included" : "Plus your materials") + "</span></p>" : "") +
    (link ? '<p class="more"><a href="' + esc(link) + '" target="_blank" rel="noopener">View on Wowhead</a></p>' : "");
  side.scrollTop = 0;
  document.getElementById("back").onclick = closeSheet;
}

function select(id) {
  state.recipe = id;
  document.querySelectorAll(".list tr.on").forEach(el => el.classList.remove("on"));
  const row = document.querySelector('.list tr[data-id="' + id + '"]');
  if (row) row.classList.add("on");
  drawCard();
  toHash();
  if (phone()) openSheet();
}
function openSheet() { document.documentElement.classList.add("sheet"); }
function closeSheet() { document.documentElement.classList.remove("sheet"); }

function wire() {
  document.getElementById("list").onclick = e => {
    const row = e.target.closest("tr[data-id]");
    if (row) select(Number(row.dataset.id));
  };
  const qbox = document.getElementById("q");
  qbox.oninput = () => { state.query = qbox.value; drawList(); };
  document.querySelectorAll("[data-cat]").forEach(a => a.onclick = e => {
    e.preventDefault();
    const el = document.getElementById("cat" + a.dataset.cat);
    if (el) el.scrollIntoView({ behavior: matchMedia("(prefers-reduced-motion: reduce)").matches ? "auto" : "smooth" });
  });
  document.querySelectorAll("[data-prof]").forEach(b => b.onclick = () => {
    state.prof = Number(b.dataset.prof); state.recipe = null; toHash(); render();
  });
  const who = document.getElementById("who");
  if (who) who.onchange = () => { state.char = Number(who.value); state.prof = 0; state.recipe = null; render(); };
}
document.addEventListener("keydown", e => { if (e.key === "Escape") closeSheet(); });

load();
