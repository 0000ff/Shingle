// Shingle: the emblem at the top of the shop, drawn live by mathematics.
// Seeds placed at just off the golden angle (2π/φ² + a hair) fall into curling spiral arms;
// the arms slowly curl and uncurl, light pulses outward along them, and now and then a seed
// flares into a star. Shingle.sigil(canvas) starts it; it draws every frame from the time alone.
(function () {
  "use strict";
  const PHI = (1 + Math.sqrt(5)) / 2;
  const TAU = Math.PI * 2;
  const GOLDEN = TAU / (PHI * PHI);        // ≈ 137.5077640°, the sunflower's angle
  const ARMS = 0.0117;                     // just off golden: where the seeds sweep into arms
  const N = 300;

  // colour from the heart outward: white-gold, gold, leaf green
  const STOPS = [[0, [255, 246, 222]], [0.45, [232, 190, 98]], [1, [118, 218, 120]]];
  function colourAt(f) {
    for (let i = 1; i < STOPS.length; i++) {
      const [f1, c1] = STOPS[i], [f0, c0] = STOPS[i - 1];
      if (f <= f1) { const u = (f - f0) / (f1 - f0); return c0.map((v, k) => Math.round(v + (c1[k] - v) * u)); }
    }
    return STOPS[STOPS.length - 1][1];
  }

  // soft glowing dots, drawn once per colour and then stamped
  const SPRITES = 24, SPR = 64;
  let sprites = null;
  function makeSprites() {
    sprites = [];
    for (let i = 0; i < SPRITES; i++) {
      const c = colourAt(i / (SPRITES - 1));
      const cv = document.createElement("canvas"); cv.width = cv.height = SPR;
      const g = cv.getContext("2d"), r = SPR / 2;
      const grad = g.createRadialGradient(r, r, 0, r, r, r);
      grad.addColorStop(0, "rgba(255,255,255,1)");
      grad.addColorStop(0.12, "rgba(" + c + ",1)");
      grad.addColorStop(0.32, "rgba(" + c + ",0.35)");
      grad.addColorStop(1, "rgba(" + c + ",0)");
      g.fillStyle = grad; g.fillRect(0, 0, SPR, SPR);
      sprites.push(cv);
    }
  }

  // a fixed, scattered "random" per seed, so each twinkles on its own beat
  const hash = n => { const x = Math.sin(n * 127.1 + 311.7) * 43758.5453; return x - Math.floor(x); };

  function fit(canvas) {
    const dpr = Math.min(3, window.devicePixelRatio || 1);
    const s = canvas.clientWidth || 150;
    canvas.width = Math.round(s * dpr); canvas.height = Math.round(s * dpr);
    const ctx = canvas.getContext("2d");
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    return { ctx, s };
  }

  function draw(ctx, s, t) {
    if (!sprites) makeSprites();
    const c = s / 2, Rs = s * 0.36, k = s / 150;
    ctx.clearRect(0, 0, s, s);
    ctx.globalCompositeOperation = "lighter";

    // a faint aura behind it all
    const aura = ctx.createRadialGradient(c, c, 0, c, c, s * 0.5);
    aura.addColorStop(0, "rgba(255,214,140,0.16)");
    aura.addColorStop(0.45, "rgba(120,200,110,0.06)");
    aura.addColorStop(1, "rgba(0,0,0,0)");
    ctx.fillStyle = aura; ctx.fillRect(0, 0, s, s);

    // the arms curl and uncurl around their most beautiful shape, and the whole head turns
    const angle = GOLDEN + ARMS + 0.0016 * Math.sin(t * TAU / 14);
    const spin = t * 0.12;
    for (let n = 1; n <= N; n++) {
      const f = n / N, r = Rs * Math.sqrt(f), a = n * angle + spin;
      const x = c + r * Math.cos(a), y = c + r * Math.sin(a);
      // light flowing outward: a pulse travels from the heart to the rim every few seconds
      const phase = Math.sqrt(f) * 2.2 - t * 0.42;
      const pulse = Math.pow(0.5 + 0.5 * Math.cos(TAU * (phase - Math.floor(phase))), 6);
      // and each seed twinkles now and then, on its own beat
      // (only one seed in six can flare, and only at the crest of its beat)
      const tw = hash(n + 3) < 0.16 ? Math.pow(Math.max(0, Math.sin(t * (0.35 + 0.6 * hash(n)) + hash(n + 7) * TAU)), 90) : 0;
      const glow = 0.28 + 0.55 * pulse + 0.6 * tw;
      const size = (1.7 + 4.4 * Math.pow(f, 0.55)) * k * (0.9 + 0.3 * pulse + 0.5 * tw);
      ctx.globalAlpha = Math.min(1, glow);
      ctx.drawImage(sprites[Math.round(f * (SPRITES - 1))], x - size, y - size, size * 2, size * 2);
      if (tw > 0.2) {                           // a flaring seed throws a little four-point star
        const L = (4 + 7 * f) * k * tw;
        for (const [dx, dy] of [[1, 0], [0, 1]]) {
          const g = ctx.createLinearGradient(x - dx * L, y - dy * L, x + dx * L, y + dy * L);
          g.addColorStop(0, "rgba(255,248,225,0)"); g.addColorStop(0.5, "rgba(255,248,225,1)"); g.addColorStop(1, "rgba(255,248,225,0)");
          ctx.globalAlpha = tw; ctx.strokeStyle = g; ctx.lineWidth = 0.9 * k;
          ctx.beginPath(); ctx.moveTo(x - dx * L, y - dy * L); ctx.lineTo(x + dx * L, y + dy * L); ctx.stroke();
        }
      }
    }
    // the bright heart
    ctx.globalAlpha = 1;
    const heart = ctx.createRadialGradient(c, c, 0, c, c, s * 0.1);
    heart.addColorStop(0, "rgba(255,250,235,0.9)");
    heart.addColorStop(1, "rgba(255,220,150,0)");
    ctx.fillStyle = heart; ctx.beginPath(); ctx.arc(c, c, s * 0.1, 0, TAU); ctx.fill();
    ctx.globalCompositeOperation = "source-over";
  }

  function start(canvas, manual) {
    let { ctx, s } = fit(canvas);
    const frame = t => draw(ctx, s, t);
    addEventListener("resize", () => { ({ ctx, s } = fit(canvas)); });
    if (manual) return frame;
    frame(0);                                   // never blank, even before the first animation frame
    const t0 = performance.now();
    const loop = now => { frame((now - t0) / 1000); requestAnimationFrame(loop); };
    requestAnimationFrame(loop);
    return frame;
  }
  window.Shingle = window.Shingle || {};
  window.Shingle.sigil = start;
})();
