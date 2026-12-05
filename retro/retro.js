// Shingle, retro edition: draws a crafter's shop (shingle.json from a GitHub
// gist) as a 1999 fan site. Same data and links as the main shop page.
"use strict";

const ICON = (name, size) => "https://wow.zamimg.com/images/wow/icons/" + (size || "medium") + "/" + name + ".jpg";
const state = { shop: null, char: 0, prof: 0, recipe: null, query: "" };
const site = document.getElementById("site");
// reduced motion stops the sparkles and the ticker; the spinning GIFs are the look, so they
// keep spinning unless you stop them (the switch in the footer, remembered on this device)
const still = matchMedia("(prefers-reduced-motion: reduce)").matches;
let frozen = false;
try { frozen = localStorage.getItem("shingle-still") === "1"; } catch (e) { /* storage blocked */ }
const gif = name => frozen ? name + ".png" : name + ".gif";

function esc(s) {
  return String(s == null ? "" : s).replace(/[&<>"']/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]);
}
function safeIcon(name) { return /^[a-z0-9_-]+$/.test(name || "") ? name : "inv_misc_questionmark"; }
function img(name, cls, size, eager) {
  return '<img class="ico ' + (cls || "") + '" src="' + ICON(safeIcon(name), size) + '" alt=""' + (eager ? "" : ' loading="lazy"') + ">";
}
function q(n) { return n >= 0 && n <= 5 ? n : 1; }
function agoText(t) {
  const d = Math.max(0, Date.now() / 1000 - t);
  if (d < 3600) return Math.max(1, Math.round(d / 60)) + " min ago";
  if (d < 86400) return Math.round(d / 3600) + " hours ago";
  return Math.round(d / 86400) + " days ago";
}
function cooldownText(sec) {
  sec = Number(sec);
  if (!(sec > 0)) return "Has a cooldown";
  const h = Math.round(sec / 3600);
  if (h >= 24 && h % 24 === 0) return h / 24 + " day cooldown";
  if (h >= 1) return h + " hour cooldown";
  return Math.max(1, Math.round(sec / 60)) + " minute cooldown";
}
// "15g" in gold; words ("free", "tip") as they are
function priceHtml(text) {
  const m = /^(\d+(?:\.\d+)?)g$/i.exec(text || "");
  if (m) return '<span class="money">' + esc(m[1]) + "g</span>";
  if (/^free$/i.test(text)) return '<span class="free">Free</span>';
  return esc(text);
}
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

async function load() {
  const params = new URLSearchParams(location.search);
  const gist = params.get("shop") || window.SHINGLE_SHOP;
  const data = params.get("data");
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
    state.shop = shop;
    fromHash();
    render();
    if (state.recipe && findRecipe(state.recipe) && matchMedia("(max-width: 900px)").matches) openSheet();
  } catch (e) {
    site.innerHTML = '<tr><td><div class="bevel loading">The cabinet is frozen shut. Try again in a minute.<br><small>(' + esc(e.message) + ")</small></div></td></tr>";
  }
}

function fromHash() {
  const [profName, id] = decodeURIComponent(location.hash.slice(1)).split("/");
  const c = char();
  const i = c.professions.findIndex(p => p.name === profName);
  if (i >= 0) state.prof = i;
  if (id && /^\d+$/.test(id)) state.recipe = Number(id);
}
function toHash() {
  const h = prof().name + (state.recipe ? "/" + state.recipe : "");
  history.replaceState(null, "", "#" + encodeURIComponent(h).replace(/%2F/g, "/"));
}

function render() {
  const c = char(), p = prof();
  const owner = /^(.+?['’]s)\s+(.+)$/.exec(title(c));
  const all = recipes(p);
  const tickerBits = [c.note, c.rule, all.length + " recipes on the shelves"].filter(Boolean);
  document.title = title(c);

  site.innerHTML =
    '<tr><td><div class="bevel banner"><table cellpadding="0" cellspacing="0" border="0"><tr>' +
      '<td class="sig"><img src="' + gif("sigil") + '" alt=""></td>' +
      '<td class="title">' +
        (owner ? '<span class="owner">' + esc(owner[1]) + "</span>" : "") +
        '<h1 data-text="' + esc(owner ? owner[2] : title(c)) + '" aria-label="' + esc(title(c)) + '"><span>' + esc(owner ? owner[2] : title(c)) + "</span></h1>" +
        (c.guild ? '<p class="guild">&lt;' + esc(c.guild) + "&gt;</p>" : "") +
        (state.shop.characters.length > 1 ? '<p><select id="who">' + state.shop.characters.map((x, i) =>
          "<option value=" + i + (i === state.char ? " selected" : "") + ">" + esc(x.name) + "</option>").join("") + "</select></p>" : "") +
      "</td>" +
      '<td class="sig"><img src="' + gif("sigil") + '" alt=""></td>' +
    "</tr></table>" +
    '<marquee class="ticker" id="ticker" scrollamount="3" behavior="scroll">' +
      tickerBits.map(t => "&nbsp;&nbsp;<b>&#10086;</b>&nbsp;&nbsp;" + esc(t)).join("") + "&nbsp;&nbsp;<b>&#10086;</b></marquee>" +
    '<div class="fire" aria-hidden="true"></div></div></td></tr>' +

    '<tr><td><table class="layout" width="100%" cellpadding="0" cellspacing="0" border="0"><tr>' +
      '<td class="nav">' + navHtml(c, p, all) + "</td>" +
      '<td class="main" id="main"></td>' +
      '<td class="side"><div class="sticky bevel" id="side"></div></td>' +
    "</tr></table></td></tr>" +

    '<tr><td><div class="foot bevel">' +
      '<div class="badges">' + badges(c) + "</div>" +
      "Restocked " + esc(agoText(c.updated)) + ' &middot; made with <a href="https://github.com/0000ff/Shingle">Shingle</a> &middot; <a href="#" id="freeze">' +
      (frozen ? "Start the spinning" : "Stop the spinning") + '</a> &middot; <a href="#top">back to top</a>' +
    "</div></td></tr>";

  if (still) { const t = document.getElementById("ticker"); if (t && t.stop) t.stop(); }
  drawList();
  drawCard();
  wire();
}

function navHtml(c, p, all) {
  const n = String(all.length).padStart(6, "0");
  return '<div class="bevel box"><p class="bar"><img src="' + gif("gem") + '" alt="">Search</p><div class="in">' +
      '<form class="search" id="search" role="search"><input id="q" type="search" placeholder="potion, lotus, +health" value="' + esc(state.query) + '" aria-label="Search recipes"><button class="btn" type="submit">Go</button></form></div></div>' +
    (c.rule ? '<div class="bevel box"><p class="bar"><img src="' + gif("gem") + '" alt="">House rule</p><div class="in rule">' + esc(c.rule) + "</div></div>" : "") +
    '<div class="bevel box hide-small"><p class="bar"><img src="' + gif("gem") + '" alt="">Shelves</p><div class="in">' +
      (c.professions.length > 1 ? '<div class="trades">' + c.professions.map((x, i) =>
        '<button class="btn" data-prof="' + i + '" aria-pressed="' + (x === p) + '">' + esc(x.name) + "</button>").join("") + "</div>" : "") +
      '<ul class="shelves">' + p.categories.map((cat, i) =>
        '<li><a href="#" data-cat="' + i + '"><img class="sp" src="' + gif("sigil-s") + '" alt="">' + esc(cat.name) + "<small>" + cat.recipes.length + "</small></a></li>").join("") + "</ul>" +
    "</div></div>" +
    '<div class="bevel box counter hide-small"><p class="bar"><img src="' + gif("gem") + '" alt="">On file</p><div class="in">' +
      '<span class="digits" aria-label="' + all.length + ' recipes">' + n.split("").map(d => "<span>" + d + "</span>").join("") + "</span>" +
      "<small>" + esc(p.name) + " " + Number(p.skill) + "/" + Number(p.max) + "</small></div></div>" +
    '<div class="bevel box midi hide-small"><p class="bar"><img src="' + gif("gem") + '" alt="">Music</p><div class="in">' +
      '<span class="file" id="midiName">&#9835; shop_theme.mid</span>' +
      '<div class="controls"><button class="btn" id="play" aria-label="Play the shop music">&#9654; Play</button><button class="btn" id="stop" aria-label="Stop the music">&#9632; Stop</button></div></div></div>';
}

function badges(c) {
  return '<a class="badge a" href="https://github.com/0000ff/Shingle"><b>SHINGLE</b>powered</a>' +
    '<span class="badge b"><b>WoW</b>FOREVER</span>' +
    (c.guild ? '<span class="badge c"><b>&lt;' + esc(c.guild.split(" ")[0].toUpperCase()) + "&gt;</b>guild crafter</span>" : "") +
    '<span class="badge d"><b>UNDER</b><span>CONSTRUCTION</span></span>';
}

function drawList() {
  const p = prof(), main = document.getElementById("main");
  let shown = 0;
  const html = p.categories.map((cat, i) => {
    const rows = cat.recipes.filter(matches);
    shown += rows.length;
    if (!rows.length) return "";
    return '<div class="bevel cat" id="cat' + i + '"><p class="bar"><img src="' + gif("gem") + '" alt="">' + esc(cat.name) +
      '<span class="n">' + rows.length + "</span></p>" +
      '<table cellpadding="0" cellspacing="0">' + rows.map(rowHtml).join("") + "</table></div>";
  }).join("");
  main.innerHTML = html || '<div class="bevel cat"><table><tr class="none"><td>Nothing on the shelves matches &ldquo;' + esc(state.query) + "&rdquo;.</td></tr></table></div>";
}

function rowHtml(r) {
  return '<tr class="r' + (r.id === state.recipe ? " on" : "") + '" data-id="' + r.id + '">' +
    '<td class="i">' + img(r.icon) + "</td>" +
    '<td class="nm"><div class="w"><img class="sp" src="' + gif("sigil-s") + '" alt=""><a href="#' + encodeURIComponent(prof().name) + "/" + r.id + '" class="q' + q(r.quality) + '" data-id="' + r.id + '">' + esc(r.name) + "</a>" +
      '<img class="sp" src="' + gif("sigil-s") + '" alt="">' +
      (r.cooldown ? '<img class="cdm" src="' + gif("gem") + '" alt="" title="' + esc(cooldownText(r.cooldown)) + '">' : "") + "</div></td>" +
    '<td class="lv">' + (r.level ? "Lv " + Number(r.level) : "") + "</td>" +
    '<td class="pr">' + (r.price ? priceHtml(r.price) : "") + "</td></tr>";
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
  const side = document.getElementById("side"), c = char(), p = prof();
  const r = state.recipe && findRecipe(state.recipe);
  if (!r) {
    side.innerHTML = '<p class="bar"><img src="' + gif("gem") + '" alt="">Selected recipe</p>' +
      '<div class="welcome"><img src="' + gif("flask") + '" width="96" height="96" alt=""><p><b>Pick a recipe</b> from the shelves to see what it does, what goes into it, and the price.</p></div>';
    return;
  }
  const lb = linkBase();
  const fx = effectHtml(r.effect);
  const mats = (r.reagents || []).map(x => {
    const it = item(x.item);
    const name = '<span class="q' + q(it.quality) + '">' + esc(it.name) + "</span>";
    return "<tr><td>" + img(it.icon, "s", "", true) + " " + (lb ? '<a href="' + esc(lb + "item=" + Number(x.item)) + '" target="_blank" rel="noopener">' + name + "</a>" : name) +
      '</td><td class="n">&times; ' + Number(x.qty) + "</td></tr>";
  }).join("");
  const link = lb ? lb + (r.item ? "item=" + Number(r.item) : "spell=" + Number(r.id)) : "";
  side.innerHTML =
    '<p class="bar"><img src="' + gif("gem") + '" alt="">Selected recipe</p>' +
    '<div class="in card">' +
      '<button class="btn back" id="back">&laquo; Back to the shelves</button>' +
      '<div class="head">' + img(r.icon, "l", "large", true) + "<div>" +
        '<h2 class="q' + q(r.quality) + '">' + esc(r.name) + "</h2>" +
        (r.level || r.cooldown ? '<p class="sub">' + [r.level ? "Requires level " + Number(r.level) : "",
          r.cooldown ? '<span class="cd"><img src="' + gif("gem") + '" alt="">' + esc(cooldownText(r.cooldown)) + "</span>" : ""].filter(Boolean).join(" &nbsp;&middot;&nbsp; ") + "</p>" : "") +
      "</div></div>" +
      (fx ? '<hr><div class="fx">' + fx + "</div>" : "") +
      (mats ? "<hr><h3>Materials</h3><table class=\"mats\">" + mats + "</table>" : "") +
      '<div class="price">' + (r.price
        ? '<div class="big">' + priceHtml(r.price) + "</div><small>" + (r.matsIncluded ? "Materials included" : "Plus your materials") + "</small>"
        : '<span class="rule-text">' + esc(c.rule || "Ask the crafter for a price.") + "</span>") + "</div>" +
      (link ? '<p class="more"><a href="' + esc(link) + '" target="_blank" rel="noopener">View on Wowhead &raquo;</a></p>' : "") +
    "</div>";
  side.scrollTop = 0;
}

function select(id) {
  state.recipe = id;
  document.querySelectorAll("tr.r.on").forEach(el => el.classList.remove("on"));
  const row = document.querySelector('tr.r[data-id="' + id + '"]');
  if (row) row.classList.add("on");
  drawCard();
  document.getElementById("back").onclick = closeSheet;
  toHash();
  if (matchMedia("(max-width: 900px)").matches) openSheet();
}
function openSheet() { document.documentElement.classList.add("sheet"); }
function closeSheet() { document.documentElement.classList.remove("sheet"); }

function wire() {
  document.getElementById("main").onclick = e => {
    const row = e.target.closest("tr.r");
    if (!row) return;
    e.preventDefault();
    select(Number(row.dataset.id));
  };
  const qbox = document.getElementById("q");
  qbox.oninput = () => { state.query = qbox.value; drawList(); };
  document.getElementById("search").onsubmit = e => { e.preventDefault(); state.query = qbox.value; drawList(); };
  document.querySelectorAll("[data-cat]").forEach(a => a.onclick = e => {
    e.preventDefault();
    const el = document.getElementById("cat" + a.dataset.cat);
    if (el) el.scrollIntoView({ behavior: still ? "auto" : "smooth" });
  });
  document.querySelectorAll("[data-prof]").forEach(b => b.onclick = () => {
    state.prof = Number(b.dataset.prof); state.recipe = null; toHash(); render();
  });
  const who = document.getElementById("who");
  if (who) who.onchange = () => { state.char = Number(who.value); state.prof = 0; state.recipe = null; render(); };
  const back = document.getElementById("back");
  if (back) back.onclick = closeSheet;
  document.getElementById("freeze").onclick = e => {
    e.preventDefault();
    frozen = !frozen;
    try { localStorage.setItem("shingle-still", frozen ? "1" : "0"); } catch (err) { /* storage blocked */ }
    render();
  };
  document.getElementById("play").onclick = Music.play;
  document.getElementById("stop").onclick = Music.stop;
}

// ---- the shop's theme: an original little loop in A minor, square-wave, played only when asked
const Music = (() => {
  // [midi note, eighths]; 0 = rest
  const MELODY = [
    [69,1],[72,1],[76,1],[81,1],[79,1],[76,1],[72,1],[74,1],
    [76,1],[74,1],[72,1],[71,1],[69,2],[71,1],[72,1],
    [77,1],[76,1],[74,1],[72,1],[74,1],[71,1],[67,1],[71,1],
    [69,1],[64,1],[69,1],[72,1],[71,1],[68,1],[69,2],
    [72,1],[76,1],[79,2],[77,1],[76,1],[74,2],
    [72,1],[74,1],[76,2],[74,1],[72,1],[71,2],
    [69,1],[72,1],[77,2],[76,1],[74,1],[72,1],[71,1],
    [72,1],[71,1],[68,1],[71,1],[69,4],
  ];
  const BASS = [45, 41, 43, 40, 45, 41, 38, 40]; // one note per bar
  const EIGHTH = 60 / 138 / 2;
  let ctx = null, timer = null, startAt = 0;
  const hz = n => 440 * Math.pow(2, (n - 69) / 12);
  function note(type, n, t, len, vol) {
    const o = ctx.createOscillator(), g = ctx.createGain();
    o.type = type; o.frequency.value = hz(n);
    g.gain.setValueAtTime(0, t);
    g.gain.linearRampToValueAtTime(vol, t + 0.01);
    g.gain.exponentialRampToValueAtTime(0.0001, t + len * 0.95);
    o.connect(g); g.connect(ctx.destination);
    o.start(t); o.stop(t + len);
  }
  function loop() {
    let t = startAt;
    for (const [n, e] of MELODY) { if (n) note("square", n, t, e * EIGHTH, 0.045); t += e * EIGHTH; }
    BASS.forEach((n, i) => { note("triangle", n, startAt + i * 8 * EIGHTH, 8 * EIGHTH, 0.09); });
    const len = t - startAt;
    startAt = t;
    timer = setTimeout(loop, (len - 0.3) * 1000);
  }
  return {
    play() {
      if (timer) return;
      ctx = ctx || new (window.AudioContext || window.webkitAudioContext)();
      ctx.resume();
      startAt = ctx.currentTime + 0.05;
      loop();
      document.getElementById("midiName").innerHTML = "&#9835; shop_theme.mid &mdash; playing";
    },
    stop() {
      clearTimeout(timer); timer = null;
      if (ctx) { ctx.close(); ctx = null; }
      const el = document.getElementById("midiName");
      if (el) el.innerHTML = "&#9835; shop_theme.mid";
    },
  };
})();

// ---- gold sparkles that trail the mouse (not on touch screens, not with reduced motion)
if (!still && matchMedia("(pointer: fine)").matches) {
  let last = 0;
  document.addEventListener("mousemove", e => {
    const now = performance.now();
    if (now - last < 45) return;
    last = now;
    const s = document.createElement("span");
    s.className = "spark";
    s.textContent = Math.random() < 0.5 ? "\u2726" : "\u2727";
    s.style.left = e.clientX + 6 + "px";
    s.style.top = e.clientY + 6 + "px";
    s.style.setProperty("--dx", (Math.random() * 16 - 8) + "px");
    document.body.appendChild(s);
    setTimeout(() => s.remove(), 800);
  });
}
document.addEventListener("keydown", e => { if (e.key === "Escape") closeSheet(); });

load();
