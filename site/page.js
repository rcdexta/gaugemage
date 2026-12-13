// The live demo in the drawn app views. Every reading here is demo data that moves on the
// app's own 2-second beat. The page works without this script; it adds motion and the controls.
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

  // Copy buttons for the install command. Without this script they stay hidden.
  for (const b of $$("[data-copy]")) {
    b.hidden = false;
    b.addEventListener("click", async () => {
      try { await navigator.clipboard.writeText(b.dataset.copy); b.textContent = "┤ copied ├"; }
      catch { b.textContent = "┤ select it to copy ├"; }
      setTimeout(() => { b.textContent = "┤ copy ├"; }, 1600);
    });
  }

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
  function svg(viewBox, paths) {
    const s = document.createElementNS("http://www.w3.org/2000/svg", "svg");
    s.setAttribute("viewBox", viewBox);
    s.setAttribute("preserveAspectRatio", "none");
    s.setAttribute("aria-hidden", "true");
    s.classList.add("fit");
    return [s, paths.map((cls) => {
      const p = document.createElementNS("http://www.w3.org/2000/svg", "path");
      p.setAttribute("class", cls);
      s.appendChild(p);
      return p;
    })];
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
  const apiS = (t) => 24 + 6 * Math.sin(t * 0.3);
  const billS = (t) => 3.1 + 0.6 * Math.sin(t * 0.6);
  const dnN = (t) => clamp(0.07 + 0.06 * Math.abs(Math.sin(t * 0.7)) + 0.85 * Math.pow(Math.max(0, Math.sin(t * 0.23)), 24));
  const upN = (t) => clamp(0.04 + 0.05 * Math.abs(Math.sin(t * 0.5 + 1)) + 0.7 * Math.pow(Math.max(0, Math.sin(t * 0.31 + 2)), 20));

  // 2-second samples, one per square block: 3.5 px squares a pixel apart fill the 358 px graph.
  const SPAN = 80;
  const heroHeat = buildHeat($("#hero-heat"), SPAN);
  const heroTotA = $("#hero-tot-a"), heroTotL = $("#hero-tot-l");

  // Cores, Clusters and User & System, drawn like the app's own CPU panel.
  const coresEl = $('[data-graph="cores"]');
  const coresGrid = coresEl.appendChild(make("div", "cores"));
  const tiles = [];
  for (const [label, a, b] of GROUPS) {
    coresGrid.appendChild(make("b", "", label));
    for (let k = 0; k < 6; k++) {
      const ci = a + k;
      if (ci >= b) { coresGrid.appendChild(make("span")); continue; }
      const tile = coresGrid.appendChild(make("div", "ct"));
      const head = tile.appendChild(make("span", "ct-h"));
      head.appendChild(make("span", "", String(ci).padStart(2, "0")));
      tiles[ci] = { pct: head.appendChild(make("b")), bars: tile.appendChild(make("span", "ct-bars")) };
    }
  }
  coresEl.appendChild(make("div", "axis")).append(make("span", "", "−60 s"), make("span", "", "Each core 0–100%"), make("span", "", "now"));

  const clustersEl = $('[data-graph="clusters"]');
  const clsGrid = clustersEl.appendChild(make("div", "cls"));
  const clusterRows = GROUPS.map(([label, a, b]) => {
    clsGrid.appendChild(make("span", "", GNAMES[label]));
    const val = clsGrid.appendChild(make("span"));
    const well = clsGrid.appendChild(make("div", "well"));
    const [s, paths] = svg(`0 0 ${SPAN - 1} 100`, ["fill", "stroke"]);
    well.appendChild(s);
    return { a, b, val, area: paths[0], line: paths[1] };
  });
  clsGrid.appendChild(make("div", "axis")).append(make("span", "", "−2 min"), make("span", "", "now"));

  const usEl = $('[data-graph="us"]');
  const usWell = usEl.appendChild(make("div", "well us"));
  const [usSvg, usPaths] = svg(`0 0 ${SPAN - 1} 100`, ["fill", "stroke", "fill sys", "stroke sys2"]);
  usWell.appendChild(usSvg);
  const usAxis = usEl.appendChild(make("div", "axis"));
  const usKeys = make("span", "keys");
  const userKey = usKeys.appendChild(make("span", "key"));
  userKey.append(make("i", "k-busy"), "User");
  const sysKey = usKeys.appendChild(make("span", "key"));
  sysKey.append(make("i", "k-sys"), "System");
  usAxis.append(make("span", "", "−2 min"), usKeys, make("span", "", "now"));

  let style = "heat";
  for (const b of $$(".seg button[data-style]")) {
    b.addEventListener("click", () => {
      style = b.dataset.style;
      for (const o of $$(".seg button[data-style]")) o.setAttribute("aria-pressed", String(o === b));
      for (const g of $$("[data-graph]")) g.hidden = g.dataset.graph !== style;
      drawStyle(t);
    });
  }

  function drawStyle(t) {
    if (style === "heat") {
      heroHeat.forEach((row, ci) => row.forEach((cell, j) => { cell.style.background = step4(lv(ci, t - (SPAN - 1) + j)); }));
      const pts = range(SPAN).map((j) => (92 - total(t - (SPAN - 1) + j) * 110).toFixed(1));
      heroTotL.setAttribute("d", linePath(pts));
      heroTotA.setAttribute("d", areaPath(pts));
    } else if (style === "cores") {
      tiles.forEach((tile, ci) => {
        tile.pct.textContent = pct0(lv(ci, t));
        heights(tile.bars, range(30).map((j) => Math.max(4, Math.round(lv(ci, t - 29 + j) * 100))), "%");
      });
    } else if (style === "clusters") {
      for (const c of clusterRows) {
        c.val.textContent = pct0(avgL(c.a, c.b, t));
        const pts = range(SPAN).map((j) => y(avgL(c.a, c.b, t - (SPAN - 1) + j)));
        c.line.setAttribute("d", linePath(pts));
        c.area.setAttribute("d", areaPath(pts));
      }
    } else {
      const all = range(SPAN).map((j) => y(total(t - (SPAN - 1) + j)));
      const sys = range(SPAN).map((j) => { const tt = t - (SPAN - 1) + j; return y(total(tt) * sysShare(tt)); });
      usPaths[0].setAttribute("d", areaPath(all));
      usPaths[1].setAttribute("d", linePath(all));
      usPaths[2].setAttribute("d", areaPath(sys));
      usPaths[3].setAttribute("d", linePath(sys));
    }
  }

  // The runs window lanes: the last 45 samples, each lane scaled to its own peak.
  function lane(name, fn, withArea) {
    const row = $(`[data-lane="${name}"]`);
    const [area, line] = withArea ? $$("path", row) : [null, $("path", row)];
    return (t) => {
      const vals = range(45).map((j) => fn(t - 44 + j));
      const mx = Math.max(...vals, 0.0001);
      const pts = vals.map((v) => (92 - (v / mx) * 78).toFixed(1));
      line.setAttribute("d", linePath(pts));
      if (area) area.setAttribute("d", areaPath(pts));
    };
  }
  const lanes = [lane("all", (t) => apiS(t) + billS(t), true), lane("mac", total, false), lane("api", apiS, true), lane("bill", billS, true)];
  const barsEls = $$("[data-bars]");
  const netDn = $("#net-dn"), netUp = $("#net-up");

  function renderLive(t) {
    const cpu = total(t);
    for (const el of barsEls) heights(el, range(16).map((ci) => Math.max(2, Math.round(lv(ci, t) * 13))), "px");
    set("cpuNow", pct0(cpu));
    set("cpuBig", pct1(cpu));
    set("uNow", pct1(cpu * (1 - sysShare(t))));
    set("sNow", pct1(cpu * sysShare(t)));
    set("netDown", kbs(dn(t)));
    set("netUp", kbs(up(t)));
    set("ethDown", kbs(dn(t) - 4.6));
    set("ethUp", kbs(up(t) - 1.2));
    const eA = avgL(0, 4, t), p1A = avgL(4, 10, t), p2A = avgL(10, 16, t);
    set("cE", pct0(eA) + " · " + eGhz(eA));
    set("cP1", pct0(p1A) + " · " + pGhz(p1A));
    set("cP2", pct0(p2A) + " · " + pGhz(p2A));
    let bi = 0, bv = -1;
    for (let ci = 0; ci < 16; ci++) { const v = lv(ci, t); if (v > bv) { bv = v; bi = ci; } }
    const [g, first] = bi < 4 ? ["E", 0] : bi < 10 ? ["P1", 4] : ["P2", 10];
    set("busiest", GNAMES[g] + " · " + String(bi - first).padStart(2, "0") + " · " + pct0(bv));
    set("gpuNow", pct1(0.19 + 0.05 * Math.sin(t * 0.21) + 0.03 * Math.sin(t * 0.77)));
    const api = apiS(t), bill = billS(t);
    [api, 5.8 + 1.2 * Math.sin(t * 0.5 + 1), 3.9 + 0.8 * Math.sin(t * 0.4 + 2), bill, 1.9 + 0.4 * Math.sin(t * 0.7), 3.2 + 0.9 * Math.sin(t * 0.9)]
      .forEach((v, i) => set("top" + i, v.toFixed(1) + "%"));
    drawStyle(t);
    set("laneAll", (api + bill).toFixed(1) + "%");
    set("laneMac", pct1(cpu));
    set("api", api.toFixed(1) + "%");
    set("bill", bill.toFixed(1) + "%");
    set("apiRow", api.toFixed(1));
    set("billRow", bill.toFixed(1));
    set("runsCpu", (api + bill).toFixed(1) + "%");
    set("compilerLive", (0.6 + 0.3 * Math.abs(Math.sin(t * 0.4))).toFixed(1) + "%");
    for (const draw of lanes) draw(t);
    netDn.setAttribute("d", "M0 50 " + range(60).map((j) => "L" + j + " " + (50 - dnN(t - 59 + j) * 46).toFixed(1)).join(" ") + " L59 50 Z");
    netUp.setAttribute("d", "M0 50 " + range(60).map((j) => "L" + j + " " + (50 + upN(t - 59 + j) * 46).toFixed(1)).join(" ") + " L59 50 Z");
  }

  // ── The window's 15 minutes: 450 samples, 2 s apart, with three missed samples left blank
  const N = 450, PEAK = 438, gaps = new Set([180, 181, 182]);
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
    ["rustc", (h) => 0.4 + 31 * h, (h) => Math.round(380 + 900 * h) + " MB", "48236", "Claude Code · api"],
    ["cargo", (h) => 0.2 + 6 * h, (h) => Math.round(120 + 220 * h) + " MB", "48211", "Claude Code · api"],
    ["node", (h, s) => 1.1 + 0.4 * Math.sin(s * 0.5), () => "182 MB", "47730", "Claude Code · api"],
    ["com.apple.WebKit.WebContent", (h, s) => 1.2 + 0.3 * Math.sin(s * 0.6), () => "533 MB", "99626", ""],
    ["iTerm2", (h, s) => 1.0 + 0.2 * Math.sin(s * 0.4), () => "682 MB", "15241", ""],
    ["claude 2.1.335", () => 0.3, () => "639 MB", "38483", "Claude Code · billing"],
    ["codex", () => 0, () => "41 MB", "51022", "Codex · web"],
  ];
  const stamp = (i) => {
    const s = 43715 + 2 * i;
    return Math.floor(s / 3600) + ":" + String(Math.floor((s % 3600) / 60)).padStart(2, "0") + ":" + String(s % 60).padStart(2, "0");
  };
  const scrub = $("#scrub"), procRows = $("#proc-rows"), procHead = $(".prochead"), gapNote = $(".gap-note");
  const moms = $$("[data-mom]");
  let sel = PEAK;

  function renderHistory() {
    const gap = gaps.has(sel), h = bump(sel), at = stamp(sel);
    const val = (v, f) => (gap ? "—" : f(v));
    const left = ((sel + 0.5) / N * 100).toFixed(2) + "%";
    for (const c of $$("[data-cursor]")) c.style.left = left;
    scrub.value = String(sel);
    scrub.setAttribute("aria-valuetext", at);
    set("selStamp", at);
    set("histChip", sel === N - 1 ? "Live" : at);
    const tot = series.tot[sel];
    set("selTotal", val(tot, pct0));
    set("compilerCpu", gap ? "—" : (0.6 + 37 * h).toFixed(1) + "%");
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
        make("span", "r dim", p[3]), make("span", "ell " + (p[0] === "codex" ? "wait" : p[4] ? "soft" : "dim"), p[4]));
      return row;
    }));
    const listed = shown.reduce((s, x) => s + x.n, 0);
    set("listed", gap ? "—" : listed.toFixed(1) + "% of " + (tot * 100).toFixed(1) + "%");
    set("unlisted", gap ? "—" : Math.max(0, tot * 100 - listed).toFixed(1) + "%");
    GROUPS.forEach(([, a, b], g) => heights(moms[g], range(b - a).map((k) => Math.max(2, Math.round((gap ? 0 : cores[a + k][sel]) * 22))), "px"));
  }
  const goTo = (i) => { sel = Math.max(0, Math.min(N - 1, i)); renderHistory(); };
  scrub.addEventListener("input", () => goTo(parseInt(scrub.value, 10)));
  for (const b of $$("[data-step]")) b.addEventListener("click", () => goTo(sel + Number(b.dataset.step)));
  $("[data-live]").addEventListener("click", () => goTo(N - 1));

  // ── The New Gauge sheet
  const IDEAS = [
    ["Graph my download speed", "Download", "Network"],
    ["Track upload bandwidth", "Upload", "Network"],
    ["Watch CPU used by WebContent", "WebContent CPU", "CPU"],
    ["Track my compiler jobs", "Compiler CPU", "CPU"],
    ["Graph disk writes per second", "Disk writes", "Disk Space"],
    ["Show swap usage over time", "Swap used", "Memory"],
    ["Watch a number from a JSON log", "", "CPU"],
  ];
  const input = $("#gauge-q"), ideasEl = $("#ideas"), paneEl = $("#gauge-pane"), asked = $("#asked");
  const gauge = { hi: 0, stage: "pick", pick: 3, matches: [] };

  function matchIdeas() {
    const words = input.value.toLowerCase().split(/\s+/).filter(Boolean);
    return IDEAS.map((_, i) => i).filter((i) => words.every((w) => (IDEAS[i][0] + " " + IDEAS[i][1]).toLowerCase().includes(w)));
  }
  function preview(i) { gauge.pick = i; gauge.stage = "preview"; paneEl.value = IDEAS[i][2]; renderGauge(); }
  function renderGauge() {
    gauge.matches = matchIdeas();
    gauge.hi = Math.min(gauge.hi, Math.max(0, gauge.matches.length - 1));
    const stage = gauge.stage === "pick" && !gauge.matches.length ? "none" : gauge.stage;
    for (const el of $$("[data-stage]")) el.hidden = el.dataset.stage !== stage;
    ideasEl.replaceChildren(...gauge.matches.map((i, pos) => {
      const b = make("button", "idea" + (pos === gauge.hi ? " sel" : ""));
      b.type = "button";
      if (pos === gauge.hi) b.setAttribute("aria-current", "true");
      b.innerHTML = '<svg class="ic" aria-hidden="true"><use href="#i-pulse"/></svg>';
      b.append(make("span", "", IDEAS[i][0]), make("span", "k", IDEAS[i][1]));
      b.addEventListener("click", () => preview(i));
      return b;
    }));
    const title = IDEAS[gauge.pick][1] || IDEAS[gauge.pick][0];
    set("pickTitle", title);
    set("pickPane", paneEl.value);
    heights($("#pv-bars"), range(32).map((j) => Math.round(clamp(0.25 + 0.3 * Math.abs(Math.sin(j * 0.55 + gauge.pick)) + 0.35 * Math.exp(-Math.pow(j - 20 - gauge.pick, 2) / 18)) * 100)), "%");
  }
  input.addEventListener("input", () => { gauge.hi = 0; gauge.stage = "pick"; asked.hidden = true; renderGauge(); });
  input.addEventListener("keydown", (e) => {
    const m = gauge.matches;
    if (gauge.stage !== "pick" || !m.length) return;
    if (e.key === "ArrowDown") { e.preventDefault(); gauge.hi = Math.min(gauge.hi + 1, m.length - 1); renderGauge(); }
    else if (e.key === "ArrowUp") { e.preventDefault(); gauge.hi = Math.max(gauge.hi - 1, 0); renderGauge(); }
    else if (e.key === "Tab" && !e.shiftKey && input.value !== IDEAS[m[gauge.hi]][0]) { e.preventDefault(); input.value = IDEAS[m[gauge.hi]][0]; gauge.hi = 0; renderGauge(); }
    else if (e.key === "Enter") { e.preventDefault(); preview(m[gauge.hi]); }
  });
  $("#ask").addEventListener("click", () => { asked.hidden = false; });
  paneEl.addEventListener("change", () => set("pickPane", paneEl.value));
  $("#gauge-cancel").addEventListener("click", () => { gauge.stage = "pick"; renderGauge(); input.focus(); });
  $("#gauge-add").addEventListener("click", () => { gauge.stage = "added"; renderGauge(); });
  $("#gauge-new").addEventListener("click", () => { gauge.stage = "pick"; gauge.hi = 0; input.value = ""; renderGauge(); input.focus(); });

  // ── Scale each drawn window or panel as a whole when its frame is narrower than it
  function fit() {
    for (const host of $$("[data-fit]")) {
      const view = host.firstElementChild, w = host.clientWidth;
      if (view.dataset.fixed) {
        const cs = getComputedStyle(host), D = Number(view.dataset.fixed);
        const avail = w - parseFloat(cs.paddingLeft) - parseFloat(cs.paddingRight);
        view.style.zoom = avail >= D ? "" : (avail / D).toFixed(4);
        if (host.dataset.fit === "hero") view.style.marginRight = avail > 620 ? "56px" : "0px";
      } else {
        const D = Number(view.dataset.fluid);
        view.style.width = w >= D ? "" : D + "px";
        view.style.zoom = w >= D ? "" : (w / D).toFixed(4);
      }
    }
    drawHistHeat();
  }
  if ("ResizeObserver" in window) {
    const ro = new ResizeObserver(fit);
    for (const host of $$("[data-fit]")) ro.observe(host);
  } else {
    window.addEventListener("resize", fit);
  }
  fit();

  let t = 0;
  renderLive(t);
  renderHistory();
  renderGauge();
  if (!matchMedia("(prefers-reduced-motion: reduce)").matches) {
    setInterval(() => { if (!document.hidden) renderLive(++t); }, 2000);
  }
})();
