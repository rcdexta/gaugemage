// The windows and panels of the film, drawn as HTML with demo data. film.js moves them into the scene.
(() => {
  "use strict";
  const $ = (s, r = document) => r.querySelector(s);
  const $$ = (s, r = document) => Array.from(r.querySelectorAll(s));
  const clamp = (v) => Math.max(0, Math.min(1, v));
  const range = (n) => Array.from({ length: n }, (_, i) => i);
  const pct0 = (v) => Math.round(clamp(v) * 100) + "%";
  const pct1 = (v) => (clamp(v) * 100).toFixed(1) + "%";
  const eGhz = (l) => (0.97 + 1.62 * l).toFixed(2) + " GHz";
  const pGhz = (l) => (1.26 + 3.25 * l).toFixed(2) + " GHz";
  const kbs = (v) => v.toFixed(1) + " KB/s";
  const step4 = (v) => (v < 0 ? "transparent" : v < 0.1 ? "rgba(10,132,255,0.16)" : v < 0.3 ? "rgba(10,132,255,0.3)" : v < 0.62 ? "rgba(10,132,255,0.5)" : "#0A84FF");
  const GROUPS = [["E", 0, 4], ["P1", 4, 10], ["P2", 10, 16]];
  const GNAMES = { E: "Efficiency", P1: "Performance 1", P2: "Performance 2" };
  const y = (v) => (96 - v * 90).toFixed(1);
  const linePath = (pts) => pts.map((p, x) => (x ? "L" : "M") + x + " " + p).join(" ");
  const areaPath = (pts) => "M0 100 " + pts.map((p, x) => "L" + x + " " + p).join(" ") + " L" + (pts.length - 1) + " 100 Z";

  function set(key, text) {
    for (const el of $$(`[data-v="${key}"]`)) if (el.textContent !== text) el.textContent = text;
  }
  function heights(el, values, unit) {
    while (el.children.length < values.length) el.appendChild(document.createElement("i"));
    values.forEach((v, i) => { el.children[i].style.height = v + unit; });
  }
  function make(tag, cls, text) {
    const el = document.createElement(tag);
    if (cls) el.className = cls;
    if (text !== undefined) el.textContent = text;
    return el;
  }
  // A heat map: one lane per core, grouped E, P1 and P2. Returns the cells by core.
  function buildHeat(el, cols) {
    const cells = [];
    for (const [label, a, b] of GROUPS) {
      const g = make("div", "hg");
      for (let ci = a; ci < b; ci++) {
        const lane = make("div", "hl");
        cells[ci] = range(cols).map(() => lane.appendChild(make("i")));
        g.appendChild(lane);
      }
      g.appendChild(make("b", "", label));
      el.appendChild(g);
    }
    return cells;
  }

  // ── Live readings, one step every 2 s
  const BASE = [0.48, 0.42, 0.38, 0.33, 0.78, 0.72, 0.66, 0.7, 0.6, 0.64, 0.3, 0.26, 0.22, 0.18, 0.15, 0.12];
  // A fixed jitter per core and sample, so the demo looks like real CPU readings rather than smooth waves.
  const jitter = (ci, t) => { const x = Math.sin(ci * 12.9898 + t * 78.233) * 43758.5453; return x - Math.floor(x) - 0.5; };
  const lv = (ci, t) => Math.max(0.02, Math.min(1, BASE[ci] + 0.18 * Math.sin(t * 0.37 + ci * 1.3) + 0.12 * Math.sin(t * 0.91 + ci * 0.7) + 0.08 * Math.sin(t * 0.13 + ci * 2.1) + 0.22 * jitter(ci, t)));
  const avgL = (a, b, t) => { let s = 0; for (let i = a; i < b; i++) s += lv(i, t); return s / (b - a); };
  const total = (t) => avgL(0, 16, t);
  const sysShare = (t) => 0.2 + 0.08 * Math.sin(t * 0.53);
  const dn = (t) => 60 + 40 * Math.abs(Math.sin(t * 0.7));
  const up = (t) => 14 + 9 * Math.abs(Math.sin(t * 0.5 + 1));
  const dnN = (t) => clamp(0.07 + 0.06 * Math.abs(Math.sin(t * 0.7)) + 0.85 * Math.pow(Math.max(0, Math.sin(t * 0.23)), 24));
  const upN = (t) => clamp(0.04 + 0.05 * Math.abs(Math.sin(t * 0.5 + 1)) + 0.7 * Math.pow(Math.max(0, Math.sin(t * 0.31 + 2)), 20));

  const barsEls = $$("[data-bars]");
  const netDn = $("#net-dn"), netUp = $("#net-up");

  function renderLive(t) {
    const cpu = total(t);
    for (const el of barsEls) heights(el, range(16).map((ci) => Math.max(2, Math.round(lv(ci, t) * 13))), "px");
    set("cpuNow", pct0(cpu));
    set("netDown", kbs(dn(t)));
    set("netUp", kbs(up(t)));
    set("ethDown", kbs(dn(t) - 4.6));
    set("ethUp", kbs(up(t) - 1.2));
    set("diskR", (11 + 6 * Math.sin(t * 0.8)).toFixed(1) + " MB/s");
    set("diskW", (1.6 + 0.9 * Math.sin(t * 0.55 + 1)).toFixed(1) + " MB/s");
    netDn.setAttribute("d", "M0 50 " + range(60).map((j) => "L" + j + " " + (50 - dnN(t - 59 + j) * 46).toFixed(1)).join(" ") + " L59 50 Z");
    netUp.setAttribute("d", "M0 50 " + range(60).map((j) => "L" + j + " " + (50 + upN(t - 59 + j) * 46).toFixed(1)).join(" ") + " L59 50 Z");
  }

  // ── The window's 15 minutes: 450 samples, 2 s apart, with three missed samples left blank
  const N = 450, PEAK = 300, gaps = new Set([180, 181, 182]);
  const bump = (i) => Math.exp(-Math.pow(i - PEAK, 2) / 260);
  const cores = range(16).map((c) => range(N).map((i) => {
    const n = 0.5 + 0.5 * Math.sin(i * 0.21 + c * 1.7) * Math.sin(i * 0.047 + c);
    const v = c < 4 ? 0.2 + 0.26 * n + 0.3 * bump(i)
      : c < 10 ? 0.04 + 0.12 * n + 0.84 * bump(i) * (0.8 + 0.2 * Math.sin(c * 2.3 + i * 0.3))
      : 0.06 + 0.16 * n + 0.6 * bump(i) * (0.7 + 0.3 * Math.sin(c * 1.9 + i * 0.5));
    return Math.max(0.01, Math.min(1, v));
  }));
  const avg = (a, b, i) => { let s = 0; for (let k = a; k < b; k++) s += cores[k][i]; return s / (b - a); };
  const series = {
    eff: range(N).map((i) => avg(0, 4, i)), p1: range(N).map((i) => avg(4, 10, i)), p2: range(N).map((i) => avg(10, 16, i)),
    tot: range(N).map((i) => avg(0, 16, i)),
    gpu: range(N).map((i) => clamp(0.14 + 0.05 * Math.sin(i * 0.13) + 0.22 * bump(i))),
    rec: range(N).map((i) => 0.06 + 0.02 * Math.abs(Math.sin(i * 0.7))),
  };
  // Lines break at a missed sample, and areas close before it: nothing gets filled in.
  const histLine = (a) => { let d = "", pen = false; a.forEach((v, j) => { if (gaps.has(j)) { pen = false; return; } d += (pen ? "L" : "M") + j + " " + y(v) + " "; pen = true; }); return d; };
  const histArea = (a) => {
    let d = "", open = false;
    for (let j = 0; j <= N; j++) {
      const on = j < N && !gaps.has(j);
      if (on && !open) { open = true; d += "M" + j + " 100 "; }
      if (on) d += "L" + j + " " + y(a[j]) + " ";
      if (!on && open) { d += "L" + (j - 1) + " 100 Z "; open = false; }
    }
    return d;
  };
  const trackPaths = {
    eff: [histArea(series.eff), histLine(series.eff)], p1: [histArea(series.p1), histLine(series.p1)], p2: [histArea(series.p2), histLine(series.p2)],
    tot: [histArea(series.tot), histLine(series.tot.map((v) => v * 0.8)), histLine(series.tot.map((v) => v * 0.2))],
    gpu: [histArea(series.gpu), histLine(series.gpu)], rec: [histLine(series.rec)],
  };
  for (const [k, ds] of Object.entries(trackPaths)) $$(`[data-track="${k}"] path`).forEach((p, i) => p.setAttribute("d", ds[i]));
  // Square blocks a pixel apart, counted back from "now": as many as the track holds, each the
  // mean of its samples.
  const histHeat = $("#hist-heat");
  let histCols = 0;
  function drawHistHeat() {
    const cols = Math.max(1, Math.ceil((histHeat.clientWidth + 1) / 4.5));
    if (cols === histCols) return;
    histCols = cols;
    histHeat.replaceChildren();
    buildHeat(histHeat, cols).forEach((row, c) => row.forEach((cell, col) => {
      const a = Math.floor((col * N) / cols), b = Math.max(a + 1, Math.floor(((col + 1) * N) / cols));
      let s = 0, miss = false;
      for (let k = a; k < b; k++) { if (gaps.has(k)) miss = true; s += cores[c][k]; }
      cell.style.background = step4(miss ? -1 : s / (b - a));
    }));
  }

  const PROCS = [
    ["rustc", (h) => 0.4 + 31 * h, (h) => (h < 0.68 ? Math.round(380 + 900 * h) + " MB" : (0.38 + 0.9 * h).toFixed(1) + " GB"), "48236", "Claude Code · api"],
    ["cargo", (h) => 0.2 + 6 * h, (h) => Math.round(120 + 220 * h) + " MB", "48211", "Claude Code · api"],
    ["node", (h, s) => 1.1 + 0.4 * Math.sin(s * 0.5), () => "182 MB", "47730", "Claude Code · api"],
    ["com.apple.WebKit.WebContent", (h, s) => 1.2 + 0.3 * Math.sin(s * 0.6), () => "533 MB", "99626", ""],
    ["iTerm2", (h, s) => 1.0 + 0.2 * Math.sin(s * 0.4), () => "682 MB", "15241", ""],
    ["claude 2.1.335", () => 0.3, () => "639 MB", "38483", "Claude Code · billing"],
  ];
  const stamp = (i) => {
    const s = 43715 + 2 * i;
    return Math.floor(s / 3600) + ":" + String(Math.floor((s % 3600) / 60)).padStart(2, "0") + ":" + String(s % 60).padStart(2, "0");
  };
  const procRows = $("#proc-rows"), procHead = $(".prochead"), gapNote = $(".gap-note");
  const moms = $$("[data-mom]");
  let sel = PEAK;

  function renderHistory() {
    const gap = gaps.has(sel), h = bump(sel), at = stamp(sel);
    const val = (v, f) => (gap ? "—" : f(v));
    const left = ((sel + 0.5) / N * 100).toFixed(2) + "%";
    for (const c of $$("[data-cursor]")) c.style.left = left;
    set("selStamp", at);
    set("histChip", sel === N - 1 ? "Live" : at);
    const tot = series.tot[sel];
    set("selTotal", val(tot, pct0));
    set("tEffV", val(series.eff[sel], pct0));
    set("tEffS", "4 cores" + (gap ? "" : " · " + eGhz(series.eff[sel])));
    set("tP1V", val(series.p1[sel], pct0));
    set("tP1S", "6 cores" + (gap ? "" : " · " + pGhz(series.p1[sel])));
    set("tP2V", val(series.p2[sel], pct0));
    set("tP2S", "6 cores" + (gap ? "" : " · " + pGhz(series.p2[sel])));
    set("tTotV", val(tot, pct1));
    set("tTotS", gap ? "User — · System —" : "User " + pct1(tot * 0.8) + " · System " + pct1(tot * 0.2));
    set("tGpuV", val(series.gpu[sel], pct1));
    set("tRecV", gap ? "—" : "4 ms");
    gapNote.hidden = !gap;
    procHead.hidden = procRows.hidden = gap;
    const shown = PROCS.map((p) => ({ p, n: p[1](h, sel) })).sort((a, b) => b.n - a.n).slice(0, 6);
    procRows.replaceChildren(...shown.map(({ p, n }, i) => {
      const row = make("div", "proc" + (i % 2 ? " alt" : ""));
      row.append(make("span", "ell", p[0]), make("span", "r", n.toFixed(1)), make("span", "r soft", p[2](h)),
        make("span", "r dim", p[3]), make("span", "ell " + (p[4] ? "soft" : "dim"), p[4]));
      return row;
    }));
    set("histSub", shown[0].p[0] + " leads measured CPU");
    const listed = shown.reduce((s, x) => s + x.n, 0);
    set("listed", gap ? "—" : listed.toFixed(1) + "% of " + (tot * 100).toFixed(1) + "%");
    set("unlisted", gap ? "—" : Math.max(0, tot * 100 - listed).toFixed(1) + "%");
    GROUPS.forEach(([, a, b], g) => heights(moms[g], range(b - a).map((k) => Math.max(2, Math.round((gap ? 0 : cores[a + k][sel]) * 22))), "px"));
  }
  const goTo = (i) => { sel = Math.max(0, Math.min(N - 1, i)); renderHistory(); };

  drawHistHeat();
  renderLive(0);
  renderHistory();
  Object.assign(Draw, { live: renderLive, go: goTo }); // film.js steps the readings and the history with these.
})();
