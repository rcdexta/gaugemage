// The two moving pictures of the app, ported from Dust.swift and PowerFlow.swift: the dust that forms the
// first number of a new gauge, and the flow of watts through the chip. page.js and the film both use this file.
window.Draw = (() => {
  "use strict";
  const clamp = (v, a = 0, b = 1) => Math.max(a, Math.min(b, v));
  const smooth = (v) => { const p = clamp(v); return p * p * (3 - 2 * p); };
  function random(seed) {
    let s = seed >>> 0 || 1;
    return () => { s ^= s << 13; s >>>= 0; s ^= s >>> 17; s ^= s << 5; s >>>= 0; return s / 4294967296; };
  }
  /// Sizes a canvas for this screen and returns its context, in CSS pixels.
  function context(canvas) {
    const scale = Math.min(3, window.devicePixelRatio || 1), w = canvas.clientWidth, h = canvas.clientHeight;
    if (canvas.width !== Math.round(w * scale) || canvas.height !== Math.round(h * scale)) {
      canvas.width = Math.round(w * scale);
      canvas.height = Math.round(h * scale);
    }
    const ctx = canvas.getContext("2d");
    ctx.setTransform(scale, 0, 0, scale, 0, 0);
    ctx.clearRect(0, 0, w, h);
    return [ctx, w, h];
  }

  // ── Dust
  const dice = random(0x9E3779B9);
  const GRAINS = Array.from({ length: 2600 }, () => ({ a: dice(), b: dice(), c: dice(), d: dice() }));
  let inked = {};
  /// Points spread over the ink of a text, measured from its left edge and its baseline.
  function points(text, font, count) {
    const key = text + "|" + font + "|" + count;
    if (inked[key]) return inked[key];
    const pad = document.createElement("canvas"), probe = pad.getContext("2d", { willReadFrequently: true });
    probe.font = font;
    const m = probe.measureText(text), up = Math.ceil(m.actualBoundingBoxAscent) + 2;
    pad.width = Math.ceil(m.width) + 4;
    pad.height = up + Math.ceil(m.actualBoundingBoxDescent) + 2;
    probe.font = font;
    probe.fillText(text, 0, up);
    const data = probe.getImageData(0, 0, pad.width, pad.height).data, ink = [];
    for (let y = 0; y < pad.height; y++) for (let x = 0; x < pad.width; x++) if (data[(y * pad.width + x) * 4 + 3] > 120) ink.push([x, y - up]);
    // An even step in a shuffled order covers every letter.
    const list = ink.length ? GRAINS.slice(0, count).map((g, i) => ink[Math.min(ink.length - 1, Math.floor((i + g.a) / count * ink.length))]) : [];
    if (Object.keys(inked).length > 12) inked = {};
    return (inked[key] = list);
  }
  /// The dust drifts, or forms `form.text` once `form.age` starts to count. The number itself fades in at the end.
  function dust(ctx, w, h, t, { loose = 150, count = 460, size = 1, ink = "#ECECEE", tint = "#5CF08F", form = null, fade = 1 } = {}) {
    const goal = form ? points(form.text, form.font, count) : [];
    for (let i = 0; i < (form ? count : loose); i++) {
      const g = GRAINS[i], radius = Math.sqrt(g.b);
      const angle = g.a * 2 * Math.PI + t * (0.22 + 0.6 * (1 - radius));
      let x = w * (0.5 + 0.47 * radius * Math.cos(angle));
      let y = h * (0.5 + 0.4 * radius * Math.sin(angle)) + 3 * Math.sin(t * 1.1 + g.c * 6.28);
      let alpha = 0.2 + 0.6 * (0.5 + 0.5 * Math.sin(t * (1 + g.d * 2) + g.c * 6.28));
      let width = (0.9 + g.d * 1.5) * size;
      if (form && goal[i]) {
        const part = smooth((form.age - 0.35 * g.c) / 0.75);
        x += (form.x + goal[i][0] - x) * part;
        y += (form.y + goal[i][1] - y) * part;
        alpha += (0.9 - alpha) * part;
        if (i >= loose) alpha *= clamp(form.age / 0.4);
        alpha *= 1 - clamp((form.age - 1.15) / 0.4);
        width += (1.3 * size - width) * part;
      }
      if (alpha * fade <= 0.004) continue;
      ctx.globalAlpha = alpha * fade;
      ctx.fillStyle = i % 4 === 0 ? ink : tint;
      ctx.beginPath();
      ctx.arc(x, y, width / 2, 0, 6.2832);
      ctx.fill();
    }
    ctx.globalAlpha = 1;
    if (form) {
      ctx.globalAlpha = clamp((form.age - 1.05) / 0.35) * fade;
      ctx.fillStyle = form.color || ink;
      ctx.font = form.font;
      ctx.fillText(form.text, form.x, form.y);
      ctx.globalAlpha = 1;
    }
  }

  // ── Power flow
  const watts = (w) => (w < 0.0995 ? Math.round(w * 1000) + " mW" : w < 9.95 ? w.toFixed(1) + " W" : Math.round(w) + " W");
  const COLORS = { p: "#3F78F5", e: "#5FBF4F", g: "#98989D" };
  const KEYS = ["p", "e", "g"];
  /// Demo rows of a busy Mac. `p`, `e` and `g` are watts on the performance cores, the efficiency cores and the
  /// GPU. `ip` and `ie` are billions of instructions per second.
  const ROWS = [
    { title: "render", detail: "1 process", p: 10, e: 0, g: 0, ip: 26, ie: 0, leaf: true },
    { title: "api", detail: "Claude Code · 31 processes", p: 4.6, e: 0.3, g: 0, ip: 13, ie: 2, leaf: true },
    { title: "website", detail: "Codex · 12 processes", p: 1.5, e: 0.2, g: 0, ip: 5, ie: 1, leaf: true },
    { title: "Google Chrome", detail: "38 processes", p: 0.9, e: 0.4, g: 0.9, ip: 3, ie: 2, leaf: true },
    { title: "Short commands", detail: "Claude Code · 36 started/s", p: 1.1, e: 0.1, g: 0, ip: 3, ie: 1, leaf: false },
    { title: "WindowServer", detail: "macOS", p: 0.4, e: 0.1, g: 0.7, ip: 1, ie: 0.6, leaf: false },
    { title: "docs", detail: "Claude Code · 11 processes", p: 0.3, e: 0.1, g: 0, ip: 1, ie: 0.5, leaf: true },
    { title: "Everything else", detail: "772 processes", p: 0.5, e: 0.5, g: 0.1, ip: 1.5, ie: 2.5, leaf: false },
  ];
  /// The measured effect of the move on an M4 Max: 10 W became 0.2 W, at 20% of the speed.
  const MOVED = { p: 0, e: 0.2, g: 0, ip: 0, ie: 5.2 };

  class Flow {
    constructor(rows = ROWS) {
      this.rows = rows.map((r) => ({ ...r, from: { ...r }, to: { ...r }, since: -9 }));
      this.dots = new Map();
      this.next = random(77);
      this.t = 0;
      this.held = false;
      for (let i = 0; i < 200; i++) this.step(1 / 30);
    }
    /// Moves the first row to the efficiency cores, or back.
    move(on) {
      const r = this.rows[0];
      this.held = on;
      r.from = { ...r };
      r.to = on ? MOVED : ROWS[0];
      r.since = this.t;
    }
    step(dt) {
      this.t += dt;
      this.rows.forEach((r, i) => {
        const part = smooth((this.t - r.since) / 0.7);
        for (const k of ["p", "e", "g", "ip", "ie"]) r[k] = r.from[k] + (r.to[k] - r.from[k]) * part;
        for (const [k, rate, crossing] of [["p", r.ip, 1.15], ["e", r.ie, 2.6]]) {
          const id = i + k, line = this.dots.get(id) || { owed: 0, list: [] };
          this.dots.set(id, line);
          line.owed += rate * dt;
          while (line.owed >= 1) { line.owed--; line.list.push({ f: 0, lane: this.next() - 0.5 }); }
          for (const d of line.list) d.f += dt / crossing;
          line.list = line.list.filter((d) => d.f <= 1);
        }
      });
    }
    sum(key) { return this.rows.reduce((s, r) => s + r[key], 0); }
    load(key, i) {
      // The busiest cores first, with a slow drift.
      const full = key === "p" ? this.sum("p") / 17 : 0.25 + this.sum("e") / 4, n = key === "p" ? 12 : 4;
      return clamp(full * (1.35 - 0.9 * ((i * 5) % n) / n) + 0.07 * Math.sin(this.t * 0.9 + i * 1.7));
    }
    /// Draws the flow into a box. `s` scales the type, and `compact` narrows the two sides.
    draw(ctx, w, h, { s = 1, compact = false, rows = this.rows.length, txt = "#ECECEE", dim = "#98989D", well = "#1C1C1E", font = '"STK Bureau Sans", -apple-system, sans-serif' } = {}) {
      const shown = this.rows.slice(0, rows - 1), rest = { title: "Everything else", detail: "", p: 0, e: 0, g: 0, ids: [] };
      this.rows.slice(rows - 1).forEach((r, k) => { for (const key of KEYS) rest[key] += r[key]; rest.detail = this.rows[this.rows.length - 1].detail; rest.ids.push(rows - 1 + k); });
      const list = [...shown.map((r, i) => ({ ...r, ids: [i] })), rest];
      const left = (compact ? 176 : 262) * s, right = (compact ? 112 : 190) * s, rowH = h / list.length;
      const gap = (compact ? 6 : 10) * s, room = h - 2 * gap;
      let top = 0;
      const blocks = [0.46, 0.28, 0.26].map((share) => { const b = { y: top, h: room * share }; top += room * share + gap; return b; });
      const most = [16.5, 2.6, 2.4];
      const per = Math.min(rowH * 0.8 / 10.2, ...blocks.map((b, i) => b.h * 0.9 / Math.max(most[i], i === 0 ? 19.3 : 0)));
      const wide = (v) => (v < 0.0005 ? 0 : Math.max(0.9 * s, v * per));
      const span = w - left - right;
      const arrive = blocks.map((b, i) => b.y + b.h / 2 - list.reduce((sum, r) => sum + wide(r[KEYS[i]]), 0) / 2);
      const yAt = (f, a, b) => a + (b - a) * f * f * (3 - 2 * f);
      const ribbons = [];
      list.forEach((r, i) => {
        const widths = KEYS.map((k) => wide(r[k]));
        let leave = (i + 0.5) * rowH - widths.reduce((a, b) => a + b, 0) / 2;
        widths.forEach((width, k) => {
          if (!width) return;
          ribbons.push({ a: leave + width / 2, b: arrive[k] + width / 2, width, key: KEYS[k], ids: r.ids });
          leave += width;
          arrive[k] += width;
        });
      });
      for (const r of ribbons) {
        ctx.globalAlpha = 0.5;
        ctx.fillStyle = COLORS[r.key];
        ctx.beginPath();
        for (let i = 0; i <= 28; i++) ctx.lineTo(left + i / 28 * span, yAt(i / 28, r.a, r.b) - r.width / 2);
        for (let i = 28; i >= 0; i--) ctx.lineTo(left + i / 28 * span, yAt(i / 28, r.a, r.b) + r.width / 2);
        ctx.fill();
      }
      ctx.globalAlpha = 1;
      ctx.fillStyle = "#FFFFFF";
      for (const r of ribbons) for (const id of r.ids) for (const d of this.dots.get(id + r.key)?.list || []) {
        ctx.beginPath();
        ctx.arc(left + d.f * span, yAt(d.f, r.a, r.b) + d.lane * Math.max(0, r.width - 3 * s), 1.25 * s, 0, 6.2832);
        ctx.fill();
      }
      ctx.textBaseline = "alphabetic";
      const text = (str, x, y, size, weight, color, align = "left", most = 0) => {
        ctx.font = `${weight} ${size * s}px ${font}`;
        ctx.fillStyle = color;
        ctx.textAlign = align;
        if (most) while (str.length > 3 && ctx.measureText(str).width > most) str = str.replace(/…$/, "").slice(0, -1) + "…";
        ctx.fillText(str, x, y);
      };
      list.forEach((r, i) => {
        const mid = (i + 0.5) * rowH, x = 24 * s, value = watts(r.p + r.e + r.g);
        ctx.font = `600 ${13 * s}px ${font}`;
        const room = left - 12 * s - ctx.measureText(value).width - 10 * s - x;
        text(r.title, x, mid - 1 * s, 13, i === list.length - 1 ? 400 : 600, i === list.length - 1 ? dim : txt, "left", room);
        text(r.detail, x, mid + 14 * s, 11.5, 400, dim, "left", room);
        text(value, left - 12 * s, mid + 5 * s, 13, 600, txt, "right");
        if (r.leaf) leaf(ctx, 9 * s, mid + 1 * s, 6 * s, i === 0 && this.held ? COLORS.e : "#6E6E73", i === 0 && this.held);
      });
      ["Performance", "Efficiency", "GPU"].forEach((title, i) => {
        const b = blocks[i], x = w - right, pad = (compact ? 7 : 10) * s;
        ctx.fillStyle = well;
        ctx.beginPath();
        ctx.roundRect(x, b.y, right, b.h, 5 * s);
        ctx.fill();
        const total = this.sum(KEYS[i]);
        text(title, x + pad, b.y + pad + 11 * s, compact ? 11 : 12, 500, dim);
        text(watts(total), x + right - pad, b.y + pad + 11 * s, compact ? 11.5 : 14, 700, txt, "right");
        const y0 = b.y + pad + 19 * s, box = b.y + b.h - pad - y0, lines = i === 0 ? 2 : 1, cells = i === 0 ? 6 : i === 1 ? 4 : 1, g = 2.5 * s;
        for (let l = 0; l < lines; l++) for (let c = 0; c < cells; c++) {
          const cw = (right - 2 * pad - g * (cells - 1)) / cells, ch = (box - g * (lines - 1)) / lines;
          ctx.globalAlpha = 0.12 + 0.88 * (i === 2 ? 0.16 + 0.04 * Math.sin(this.t) : this.load(KEYS[i], l * cells + c));
          ctx.fillStyle = COLORS[KEYS[i]];
          ctx.beginPath();
          ctx.roundRect(x + pad + c * (cw + g), y0 + l * (ch + g), cw, ch, 2.5 * s);
          ctx.fill();
        }
        ctx.globalAlpha = 1;
      });
      ctx.textAlign = "left";
    }
  }
  function leaf(ctx, x, y, r, color, full) {
    ctx.save();
    ctx.translate(x, y);
    ctx.scale(r / 6, r / 6);
    ctx.strokeStyle = ctx.fillStyle = color;
    ctx.lineWidth = 1.3;
    ctx.lineCap = "round";
    ctx.beginPath();
    ctx.moveTo(-6, -4);
    ctx.bezierCurveTo(-1, -6, 6, -4, 5, 3);
    ctx.bezierCurveTo(1, 6, -6, 4, -6, -4);
    if (full) ctx.fill(); else ctx.stroke();
    ctx.beginPath();
    ctx.moveTo(-2, -1);
    ctx.quadraticCurveTo(3, 1, 6.5, 6);
    ctx.stroke();
    ctx.restore();
  }
  return { clamp, smooth, random, context, dust, points, watts, Flow, ROWS, MOVED };
})();
