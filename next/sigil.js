// Shingle: the emblem at the top of the shop, drawn live by mathematics.
// Seeds placed at the golden angle (2π/φ²) sit evenly apart, the way a sunflower packs them.
// Over each breath the angle leans a hair away, so the seeds drift toward curling arms and
// settle apart again; the heart is stirred like a potion, and light flows outward. Shingle.sigil(canvas) starts it; every frame comes
// from the time alone.
(function () {
  "use strict";
  const PHI = (1 + Math.sqrt(5)) / 2;
  const TAU = Math.PI * 2;
  const GOLDEN = TAU / (PHI * PHI);        // ≈ 137.5077640°, the sunflower's angle
  const LEAN = 0.0062;                     // how far each breath leans from golden toward arms
  const BREATH = 18;                       // seconds per breath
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

    // each breath starts at golden (seeds apart), leans toward arms, and comes back
    // (squared, so it lingers with the seeds apart before each breath)
    const b = 0.5 - 0.5 * Math.cos(t * TAU / BREATH);
    const angle = GOLDEN + LEAN * b * b;
    const spin = t * 0.12;
    const stir = 0.55 * Math.sin(t * TAU / 11);          // the stirring: the heart swings ahead, then behind
    for (let n = 1; n <= N; n++) {
      const f = n / N, r = Rs * Math.sqrt(f);
      const a = n * angle + spin + stir * Math.pow(1 - Math.sqrt(f), 1.6);
      const x = c + r * Math.cos(a), y = c + r * Math.sin(a);
      // light flowing outward: a pulse travels from the heart to the rim every few seconds
      const phase = Math.sqrt(f) * 2.2 - t * 0.42;
      const pulse = Math.pow(0.5 + 0.5 * Math.cos(TAU * (phase - Math.floor(phase))), 6);
      const size = (1.5 + 3.4 * Math.pow(f, 0.55)) * k * (0.9 + 0.3 * pulse);
      ctx.globalAlpha = Math.min(1, 0.3 + 0.6 * pulse);
      ctx.drawImage(sprites[Math.round(f * (SPRITES - 1))], x - size, y - size, size * 2, size * 2);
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
