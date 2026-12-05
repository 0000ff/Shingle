// Shingle: the emblem at the top of the shop, drawn live by mathematics.
//   seed    - a seed head at the golden angle (2π/φ²), swept a hair either side so its spirals
//             dissolve and re-form, ringed by circles turning at ratios of φ
//   alembic - an alchemist's flask traced by a chain of rotating circles (a Fourier series)
// Shingle.sigil(canvas, kind) starts one; it redraws every frame from the time alone.
(function () {
  "use strict";
  const PHI = (1 + Math.sqrt(5)) / 2;
  const TAU = Math.PI * 2;
  const GOLDEN = TAU / (PHI * PHI);          // ≈ 137.5077640°
  const GOLD = [216, 176, 90], LEAF = [126, 214, 110], BONE = [244, 239, 228];
  const rgba = (c, a) => "rgba(" + c[0] + "," + c[1] + "," + c[2] + "," + a + ")";
  const mix = (a, b, t) => [0, 1, 2].map(i => Math.round(a[i] + (b[i] - a[i]) * t));

  function fit(canvas) {
    const dpr = Math.min(3, window.devicePixelRatio || 1);
    const s = canvas.clientWidth || 132;
    canvas.width = Math.round(s * dpr); canvas.height = Math.round(s * dpr);
    const ctx = canvas.getContext("2d");
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    return { ctx, s };
  }

  // the ring both emblems sit in: twelve hours of the alchemist's clock, and seven metals
  function ring(ctx, c, R, t) {
    ctx.lineWidth = Math.max(1, R / 90);
    ctx.strokeStyle = rgba(GOLD, 0.85);
    ctx.beginPath(); ctx.arc(c, c, R * 0.97, 0, TAU); ctx.stroke();
    ctx.strokeStyle = rgba(GOLD, 0.4);
    ctx.beginPath(); ctx.arc(c, c, R * 0.885, 0, TAU); ctx.stroke();
    const a0 = t * 0.06;
    for (let k = 0; k < 12; k++) {
      const a = a0 + k * TAU / 12, long = k % 3 === 0;
      const r1 = R * (long ? 0.885 : 0.915), r2 = R * 0.97;
      ctx.strokeStyle = rgba(GOLD, long ? 0.9 : 0.55);
      ctx.beginPath(); ctx.moveTo(c + r1 * Math.cos(a), c + r1 * Math.sin(a)); ctx.lineTo(c + r2 * Math.cos(a), c + r2 * Math.sin(a)); ctx.stroke();
    }
    const b0 = -t * 0.06 * PHI;                // turns the other way, at φ times the speed
    for (let k = 0; k < 7; k++) {
      const a = b0 + k * TAU / 7, x = c + R * 0.927 * Math.cos(a), y = c + R * 0.927 * Math.sin(a), d = R * 0.026;
      ctx.fillStyle = rgba(GOLD, 0.95);
      ctx.beginPath(); ctx.moveTo(x, y - d * 1.5); ctx.lineTo(x + d, y); ctx.lineTo(x, y + d * 1.5); ctx.lineTo(x - d, y); ctx.closePath(); ctx.fill();
    }
  }

  // ---- the golden seed head
  function seed(ctx, s, t) {
    const c = s / 2, R = s / 2 - 1;
    ring(ctx, c, R, t);
    const N = 340, Rs = R * 0.8;
    // the angle drifts across golden and back: at golden the seeds pack perfectly; a hair off,
    // they line up into spokes and spiral arms that wheel and re-form
    const sweep = Math.sin(t * 0.07) * Math.abs(Math.sin(t * 0.07 * PHI));
    const angle = GOLDEN + 0.022 * sweep * sweep * Math.sign(sweep);
    const spin = t * 0.09;
    ctx.globalCompositeOperation = "lighter";
    for (let n = 1; n <= N; n++) {
      const f = n / N, r = Rs * Math.sqrt(f), a = n * angle + spin;
      const x = c + r * Math.cos(a), y = c + r * Math.sin(a);
      const wave = 0.5 + 0.5 * Math.sin(Math.sqrt(n) * 1.25 - t * 1.6);   // ripples breathing outward
      const col = f < 0.5 ? mix(BONE, GOLD, f / 0.5) : mix(GOLD, LEAF, (f - 0.5) / 0.5);
      const size = (0.35 + 1.7 * Math.pow(f, 0.6)) * (s / 132);
      ctx.fillStyle = rgba(col, 0.35 + 0.6 * wave);
      ctx.beginPath(); ctx.arc(x, y, size * (0.8 + 0.35 * wave), 0, TAU); ctx.fill();
    }
    const g = ctx.createRadialGradient(c, c, 0, c, c, R * 0.22);
    g.addColorStop(0, rgba(BONE, 0.55)); g.addColorStop(1, rgba(GOLD, 0));
    ctx.fillStyle = g; ctx.beginPath(); ctx.arc(c, c, R * 0.22, 0, TAU); ctx.fill();
    ctx.globalCompositeOperation = "source-over";
  }

  // ---- the alembic: a flask outline, broken into rotating circles
  function flaskOutline(n) {
    // a round-bottomed flask, centred on 0,0, about 2 units tall
    const pts = [];
    const bulbR = 0.62, bulbY = 0.34, neckW = 0.13, neckTop = -0.95, lip = 0.19;
    const join = Math.asin(neckW / bulbR);                                  // where the neck meets the bulb
    const seg = [];
    // right side of the neck, lip, left side, then round the bulb
    seg.push(t => [neckW, bulbY - bulbR * Math.cos(join) + (neckTop - (bulbY - bulbR * Math.cos(join))) * t]);
    seg.push(t => [neckW + (lip - neckW) * Math.min(1, t * 2), neckTop - 0.06 * Math.max(0, t * 2 - 1)]);
    seg.push(t => [lip - 2 * lip * t, neckTop - 0.06]);
    seg.push(t => [-lip + (lip - neckW) * Math.min(1, t * 2), neckTop - 0.06 + 0.06 * Math.max(0, t * 2 - 1)]);
    seg.push(t => [-neckW, neckTop + ((bulbY - bulbR * Math.cos(join)) - neckTop) * t]);
    seg.push(t => { const a = -Math.PI / 2 - join - t * (TAU - 2 * join); return [bulbR * Math.cos(a), bulbY + bulbR * Math.sin(a)]; });
    const weights = [0.13, 0.05, 0.08, 0.05, 0.13, 0.56];
    for (let i = 0; i < seg.length; i++) {
      const m = Math.round(n * weights[i]);
      for (let k = 0; k < m; k++) pts.push(seg[i](k / m));
    }
    return pts;
  }
  function dft(pts) {
    const N = pts.length, out = [];
    for (let k = -Math.floor(N / 2); k < Math.ceil(N / 2); k++) {
      let re = 0, im = 0;
      for (let n = 0; n < N; n++) {
        const a = -TAU * k * n / N;
        re += pts[n][0] * Math.cos(a) - pts[n][1] * Math.sin(a);
        im += pts[n][0] * Math.sin(a) + pts[n][1] * Math.cos(a);
      }
      re /= N; im /= N;
      out.push({ k, amp: Math.hypot(re, im), phase: Math.atan2(im, re) });
    }
    return out.sort((a, b) => b.amp - a.amp);
  }
  let terms = null;
  function alembic(ctx, s, t) {
    const c = s / 2, R = s / 2 - 1;
    ring(ctx, c, R, t);
    if (!terms) terms = dft(flaskOutline(256)).filter(x => x.k !== 0).slice(0, 48);
    const scale = R * 0.62, period = 9;                      // one drawing every 9 seconds
    const tip = u => {
      let x = c, y = c + R * 0.04;
      for (const f of terms) { const a = f.k * TAU * u + f.phase; x += f.amp * scale * Math.cos(a); y += f.amp * scale * Math.sin(a); }
      return [x, y];
    };
    const u = (t / period) % 1;
    // the trace: the last full turn, fading from bright at the pen to faint behind it
    ctx.globalCompositeOperation = "lighter";
    ctx.lineCap = "round"; ctx.lineJoin = "round";
    const steps = 420;
    let prev = tip(u - 1 / steps * steps);
    for (let i = steps - 1; i >= 0; i--) {
      const p = tip(u - i / steps), age = i / steps;
      ctx.strokeStyle = rgba(LEAF, 0.08 + 0.85 * Math.pow(1 - age, 1.6));
      ctx.lineWidth = (1 + 1.4 * (1 - age)) * (s / 132);
      ctx.beginPath(); ctx.moveTo(prev[0], prev[1]); ctx.lineTo(p[0], p[1]); ctx.stroke();
      prev = p;
    }
    ctx.globalCompositeOperation = "source-over";
    // the circles themselves, biggest first, each riding on the last
    let x = c, y = c + R * 0.04;
    ctx.lineWidth = Math.max(0.6, s / 300);
    for (let i = 0; i < 16; i++) {
      const f = terms[i], r = f.amp * scale, a = f.k * TAU * u + f.phase;
      ctx.strokeStyle = rgba(GOLD, 0.28 - i * 0.012);
      ctx.beginPath(); ctx.arc(x, y, r, 0, TAU); ctx.stroke();
      const nx = x + r * Math.cos(a), ny = y + r * Math.sin(a);
      ctx.strokeStyle = rgba(GOLD, 0.75 - i * 0.035);
      ctx.beginPath(); ctx.moveTo(x, y); ctx.lineTo(nx, ny); ctx.stroke();
      x = nx; y = ny;
    }
    const p = tip(u);
    ctx.fillStyle = rgba(BONE, 0.95);
    ctx.beginPath(); ctx.arc(p[0], p[1], 1.6 * (s / 132), 0, TAU); ctx.fill();
  }

  const KINDS = { seed, alembic };
  function start(canvas, kind, manual) {
    const draw = KINDS[kind] || seed;
    let { ctx, s } = fit(canvas);
    const frame = t => { ctx.clearRect(0, 0, s, s); draw(ctx, s, t); };
    addEventListener("resize", () => { ({ ctx, s } = fit(canvas)); });
    if (manual) return frame;
    frame(0);                                   // never blank, even before the first animation frame
    const t0 = performance.now();
    const loop = now => { frame((now - t0) / 1000); requestAnimationFrame(loop); };
    requestAnimationFrame(loop);
    return frame;  // for recording previews: frame(seconds)
  }
  window.Shingle = window.Shingle || {};
  window.Shingle.sigil = start;
})();
