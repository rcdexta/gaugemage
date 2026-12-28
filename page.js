// The live parts of the page. The drawn app uses demo data. The wish in the hero and the readings of the chip section
// are real values from an M4 Max. Labels, formats and colors follow the Swift sources.
(() => {
  "use strict";
  const $ = (s, el = document) => el.querySelector(s), $$ = (s, el = document) => [...el.querySelectorAll(s)];
  const SVG = "http://www.w3.org/2000/svg", calm = matchMedia("(prefers-reduced-motion: reduce)");
  const range = (n) => Array.from({ length: n }, (_, i) => i), clamp = (v) => Math.max(0, Math.min(1, v));
  const pct0 = (v) => Math.round(clamp(v) * 100) + "%", pct1 = (v) => (clamp(v) * 100).toFixed(1) + "%", two = (n) => String(n).padStart(2, "0");
  // As in Reading.swift.
  const watts = (w) => (w < 0.0995 ? Math.round(w * 1000) + " mW" : w < 9.95 ? w.toFixed(1) + " W" : Math.round(w) + " W");
  const bytes = (v) => { for (const [f, u] of [[1e9, "GB"], [1e6, "MB"], [1e3, "KB"]]) if (v >= f) return (v / f).toFixed(v / f >= 100 ? 0 : 1) + " " + u; return v.toFixed(0) + " B"; };
  const VALUES = {}, set = (key, text) => { VALUES[key] = text; for (const el of $$(`[data-v="${key}"]`)) if (el.textContent !== text) el.textContent = text; };
  const el = (html) => { const t = document.createElement("template"); t.innerHTML = html; return t.content.firstElementChild; };
  const path = (d, attrs = {}) => { const p = document.createElementNS(SVG, "path"); p.setAttribute("d", d); for (const [k, v] of Object.entries(attrs)) p.setAttribute(k, v); return p; };
  const line = (a) => "M" + a.map((v, j) => j + " " + (97 - v * 92).toFixed(1)).join(" L");
  const area = (a) => "M0 100 L" + line(a).slice(1) + ` L${a.length - 1} 100 Z`;
  const svg = (w, h, inner, label) => `<svg viewBox="0 0 ${w} 100" preserveAspectRatio="none" style="height:${h}px" ${label ? `role="img" aria-label="${label}"` : 'aria-hidden="true"'}>${inner}</svg>`;
  const trace = (a) => `<path d="${area(a)}" fill="#5A93FF" fill-opacity=".34"/><path d="${line(a)}" fill="none" stroke="#5A93FF" stroke-width="1.5" stroke-linejoin="round" vector-effect="non-scaling-stroke"/>`;

  for (const b of $$("[data-copy]")) b.addEventListener("click", async () => {
    try { await navigator.clipboard.writeText("curl -fsSL https://gaugemage.app/install | sh"); b.textContent = "Copied"; } catch { b.textContent = "Select it to copy"; }
    setTimeout(() => (b.textContent = "Copy"), 1600);
  });

  // ── The wish: 80.7 hours of battery. The height is the charge that is left. The color is the time of day.
  const HOURS = 80.7, DAYS = ["Monday", "Tuesday", "Wednesday", "Thursday"];
  const SKY = [[0, [36, 66, 84]], [4.5, [50, 72, 104]], [6, [214, 96, 62]], [7.5, [246, 158, 74]], [10, [255, 220, 150]], [13, [255, 244, 214]], [16, [255, 214, 132]], [18, [244, 138, 62]], [19.3, [196, 78, 78]], [20.6, [98, 66, 110]], [22, [46, 66, 98]], [24, [36, 66, 84]]];
  const skyAt = (h) => { const d = h % 24; let i = 1; while (SKY[i][0] < d) i++; const [a, x] = SKY[i - 1], [b, y] = SKY[i]; return x.map((v, k) => Math.round(v + (y[k] - v) * (d - a) / (b - a))); };
  const clock = (h) => { const m = Math.round((h + 6) * 60), hr = Math.floor(m / 60), d = hr % 24; return DAYS[Math.floor(hr / 24)] + " at " + (d % 12 || 12) + ":" + two(m % 60) + (d < 12 ? " a.m." : " p.m."); };
  const sky = $("#sky"), at = $("#sky-at"), hours = $("#hours"), moment = $("#moment"), words = $("#wish"), caret = $("#caret"), answer = $("#answer");
  const WISH = words.textContent, REST = moment.textContent;
  let grown = 1, spot = null, run = 0;
  function drawSky() {
    const w = sky.clientWidth, h = sky.clientHeight, dpr = Math.min(2, devicePixelRatio || 1);
    if (!w) return;
    if (sky.width !== Math.round(w * dpr) || sky.height !== Math.round(h * dpr)) { sky.width = Math.round(w * dpr); sky.height = Math.round(h * dpr); }
    const x = sky.getContext("2d"), pitch = w > 700 ? 5 : 3.5, wide = pitch * 0.62, n = Math.floor(w / pitch);
    x.setTransform(dpr, 0, 0, dpr, 0, 0);
    x.clearRect(0, 0, w, h);
    for (let i = 0; i < n; i++) {
      const f = (i + 0.5) / n, hour = f * HOURS, rise = 1 - Math.pow(1 - clamp((grown * 1.18 - f) / 0.18), 3);
      if (!rise) continue;
      const near = spot === null ? 0 : Math.exp(-Math.pow((hour - spot) / 1.5, 2));
      const tall = Math.max(3, (h - 26) * (1 - f) * rise + near * 14), y = h - tall, rgb = skyAt(hour + 6).join(","), paint = x.createLinearGradient(0, y, 0, h);
      paint.addColorStop(0, `rgba(${rgb},1)`); paint.addColorStop(0.35, `rgba(${rgb},.86)`); paint.addColorStop(1, `rgba(${rgb},.3)`);
      x.globalAlpha = spot === null || hour <= spot + 0.5 ? 1 : 0.28;
      x.fillStyle = paint;
      x.beginPath();
      x.roundRect(i * pitch + (w - n * pitch) / 2, y, wide, tall + 4, wide / 2);
      x.fill();
    }
    x.globalAlpha = 1;
  }
  function finish() { cancelAnimationFrame(run); grown = 1; words.textContent = WISH; caret.style.opacity = 0; answer.style.opacity = 1; }
  function point(h) {
    finish();
    spot = h;
    const left = Math.round((1 - h / HOURS) * 100);
    hours.textContent = h.toFixed(1);
    moment.textContent = clock(h) + ", with " + left + "% of the battery left.";
    at.setAttribute("aria-valuetext", h.toFixed(1) + " hours, " + left + "% left");
    drawSky();
  }
  function rest() { spot = null; at.value = 807; hours.textContent = "80.7"; moment.textContent = REST; at.setAttribute("aria-valuetext", "80.7 hours, battery empty"); drawSky(); }
  at.addEventListener("input", () => point(at.value / 10));
  at.addEventListener("pointermove", (e) => { const b = sky.getBoundingClientRect(); point(clamp((e.clientX - b.left) / b.width) * HOURS); });
  at.addEventListener("pointerleave", rest);
  at.addEventListener("blur", rest);
  new ResizeObserver(drawSky).observe(sky);
  drawSky();
  // The wish types itself once. Then the hours fill in, and the number counts up with them.
  if (!calm.matches) {
    const t0 = performance.now(), typing = 1300, filling = 3000;
    words.textContent = " ";
    answer.style.opacity = 0;
    grown = 0;
    const frame = (now) => {
      const t = now - t0;
      if (t > typing + 250 + filling) { finish(); rest(); return; }
      words.textContent = WISH.slice(0, Math.ceil(WISH.length * clamp(t / typing))) || " ";
      caret.style.opacity = t < typing + 250 ? 1 : 0;
      const p = clamp((t - typing - 250) / filling);
      grown = p < 0.5 ? 2 * p * p : 1 - Math.pow(-2 * p + 2, 2) / 2;
      answer.style.opacity = clamp(p * 8);
      hours.textContent = (HOURS * grown).toFixed(1);
      drawSky();
      run = requestAnimationFrame(frame);
    };
    run = requestAnimationFrame(frame);
  }

  // ── The CPU panel: 14 minutes as 410 samples, one square for 5 of them. The minutes repeat, so the demo keeps moving.
  $("#core path").setAttribute("d", range(98).map((i) => `M${i + 2} 0h.68v10h-.68z`).join(""));
  const M = 410, KINDS = ["Efficiency", "Performance 1", "Performance 2"], BANKS = [[0, 4], [4, 10], [10, 16]], bank = (c) => (c < 4 ? 0 : c < 10 ? 1 : 2);
  const HEAT = ["#2A3444", "#344A73", "#4567AB", "#5A93FF"], band = (v) => (v < 0.1 ? 0 : v < 0.3 ? 1 : v < 0.62 ? 2 : 3);
  const hz = (v, g) => (g ? 1.26 + 3.25 * v : 0.97 + 1.62 * v).toFixed(2) + " GHz";
  const noise = (a, b) => { const x = Math.sin(a * 12.9898 + b * 78.233) * 43758.5453; return x - Math.floor(x) - 0.5; };
  function load(c, sample) {
    const i = ((sample % M) + M) % M, g = bank(c), within = (a, b) => i >= a && i < b;
    let v = [0.4, 0.075, 0.24][g] - (c - BANKS[g][0]) * [0.05, 0.004, 0.022][g] + (0.04 * Math.sin(i * 0.05) + 0.12 * noise(c, i)) * (g === 1 ? 0.45 : 1) + 0.5 * Math.pow(Math.max(0, noise(99, i)) * 2, 7);
    if (within(242, 305)) v = g ? 0.93 + 0.12 * noise(c, i) : v + 0.32;
    if (g === 0 && (within(217, 255) || within(270, 322))) v = 0.8 - (c % 3) * 0.05 + 0.2 * noise(c, i);
    if (within(305, 325) && g) v += 0.2 * (325 - i) / 20;
    if (within(337, 344) && (g !== 1 || c < 6)) v = 0.8;
    if (within(371, 377) && g) v = 0.86;
    return Math.max(0.02, Math.min(1, v));
  }
  const GRAPHS = {
    0: (L, tot) => {
      const d = ["", "", "", ""];
      L.forEach((row, c) => range(82).forEach((x) => (d[band(row[x * 5 + 2])] += `M${x} ${(c + bank(c) * 0.8).toFixed(1)}h.84v.84h-.84z`)));
      const label = (t, top) => `<b aria-hidden="true" style="top:${top}%">${t}</b>`;
      return `<div class="heat"><svg viewBox="0 0 82 17.6" role="img" aria-label="Demo: the load of 16 cores over 14 minutes, with one long busy stretch">${d.map((p, i) => `<path d="${p}" fill="${HEAT[i]}"/>`).join("")}</svg>${label("E", 9)}${label("P1", 34)}${label("P2", 69)}</div>` + svg(409, 54, trace(tot));
    },
    1: (L) => BANKS.map(([a, b], g) => `<div class="tiles"><b>${["E", "P1", "P2"][g]}</b>` + range(b - a).map((k) => `<div><div class="between"><span>${two(a + k)}</span><b>${pct0(L[a + k][M - 1])}</b></div><svg aria-hidden="true" viewBox="0 0 30 10" preserveAspectRatio="none" style="height:24px"><path fill="#5A93FF" d="${L[a + k].slice(-30).map((v, j) => `M${j} 10v-${Math.max(0.4, v * 10).toFixed(1)}h.75V10z`).join("")}"/></svg></div>`).join("") + "</div>").join(""),
    2: (L, tot, cl) => cl.map((a, g) => `<div class="lines"><span>${KINDS[g]}</span><b class="r">${pct0(a[M - 1])}</b>${svg(409, 62, trace(a))}</div>`).join(""),
    3: (L, tot) => svg(409, 212, `<path d="${area(tot)}" fill="#5A93FF"/><path d="${area(tot.map((v) => v * 0.45))}" fill="#3C5890"/>`, "Demo: user CPU on top of system CPU over 14 minutes"),
  };
  const KEYS = [[["Idle", HEAT[0]], ["Light", HEAT[1]], ["Moderate", HEAT[2]], ["Busy", HEAT[3]]], [["Each core 0–100%"]], [], [["User", "#5A93FF"], ["System", "#3C5890"]]];
  const SHARES = [0.24, 0.1, 0.085, 0.04, 0.026], shareCells = $$("#apps .app > :last-child");
  let style = 0, beat = 0, cpu = null;
  function renderCPU() {
    const L = range(16).map((c) => range(M).map((j) => load(c, beat + j))), mean = (a, b) => range(M).map((j) => { let s = 0; for (let c = a; c < b; c++) s += L[c][j]; return s / (b - a); });
    const tot = mean(0, 16), cl = BANKS.map(([a, b]) => mean(a, b)), last = M - 1, whole = Math.round(tot[last] * 1000) / 10, sys = Math.round(whole * 4.5) / 10;
    const [top, core] = L.map((r, c) => [r[last], c]).sort((a, b) => b[0] - a[0])[0], shares = SHARES.map((x) => Math.round(tot[last] * x * 1000) / 10);
    set("cpu0", pct0(tot[last])); set("cpu", whole.toFixed(1) + "%"); set("split", `User ${(whole - sys).toFixed(1)}% · System ${sys.toFixed(1)}%`);
    cl.forEach((a, g) => set("c" + g, pct0(a[last]) + " · " + hz(a[last], g)));
    set("hot", `${KINDS[bank(core)]} · ${two(core)} · ${pct0(top)}`);
    [...shares, whole - shares.reduce((a, b) => a + b, 0)].forEach((v, i) => (shareCells[i].textContent = v.toFixed(1) + "%"));
    [...shares, whole - shares.reduce((a, b) => a + b, 0)].forEach((v, i) => set("s" + i, v.toFixed(1) + "%"));
    set("agents", `4 active · 0 idle · ${(shares[0] + shares[4] + 0.4).toFixed(1)}% CPU · 4.8 GB`);
    cpu = { L, tot, cl };
    $("#graph").innerHTML = GRAPHS[style](L, tot, cl);
  }
  const styles = $$("#styles button");
  function pick(n) {
    style = n;
    styles.forEach((b, i) => b.setAttribute("aria-pressed", i === n));
    $("#from").textContent = n === 1 ? "−60 s" : "−14 min";
    $("#keys").innerHTML = KEYS[n].map(([t, c]) => `<span>${c ? `<i style="background:${c}"></i>` : ""}${t}</span>`).join("");
    renderCPU();
  }
  styles.forEach((b, i) => b.addEventListener("click", () => pick(i)));

  // ── Power: watts per row on the performance cores, the efficiency cores and the GPU
  const ROWS = [["render", "1 process", 10, 0, 0], ["api", "Claude Code · 31 processes", 4.6, 0.3, 0], ["website", "Codex · 12 processes", 1.5, 0.2, 0], ["Google Chrome", "38 processes", 0.9, 0.4, 0.9], ["Short commands", "Claude Code · 36 started/s", 1.1, 0.1, 0], ["WindowServer", "macOS", 0.4, 0.1, 0.7], ["docs", "Claude Code · 11 processes", 0.3, 0.1, 0], ["Everything else", "772 processes", 0.5, 0.5, 0.1]];
  const ROW_H = [108, 70, 59, 59, 59, 59, 59, 59], BLOCKS = [["Performance", 0, 262, 12, 6, "#2F6BF2"], ["Efficiency", 276, 128, 4, 4, "#3B9A36"], ["GPU", 418, 114, 1, 1, "#7E8A83"]];
  // Returns the function that draws the rows, the ribbons and the cores of one flow.
  const makeFlow = (names, flow, cores, blocks, heights, scale, detail) => {
    const jobs = heights.map((h) => { const row = el(`<div class="job" style="height:${h}px"><span><b></b><span class="${detail}"></span></span><b></b></div>`); names.append(row); return [$("b", row), $("span span", row), row.lastElementChild]; });
    const chips = blocks.map(([name, , h, n, cols]) => { const box = el(`<div style="height:${h}px"><div class="between"><span>${name}</span><b></b></div><div class="cells" style="grid-template-columns:repeat(${cols},minmax(0,1fr))">${"<i></i>".repeat(n)}</div></div>`); cores.append(box); return { w: $("b", box), cells: $$("i", box) }; });
    return (rows) => {
      const sum = [2, 3, 4].map((c) => rows.reduce((s, r) => s + r[c], 0));
      const wide = (v) => (v < 0.0005 ? 0 : Math.max(scale > 5 ? 1.6 : 1, v * scale)), f = (n) => n.toFixed(1), ribbons = [], dots = [];
      const arrive = blocks.map(([, y, h], i) => y + h / 2 - rows.reduce((s, r) => s + wide(r[i + 2]), 0) / 2);
      let top = 0;
      rows.forEach((r, i) => {
        const w = [2, 3, 4].map((c) => wide(r[c]));
        let y = top + heights[i] / 2 - (w[0] + w[1] + w[2]) / 2;
        top += heights[i];
        [r[0], r[1], watts(r[2] + r[3] + r[4])].forEach((t, c) => { if (jobs[i][c].textContent !== t) jobs[i][c].textContent = t; });
        w.forEach((h, c) => {
          if (!h) return;
          const a = y, b = arrive[c], n = h > 60 ? 4 : h > 25 ? 2 : h > 5 ? 1 : 0;
          ribbons.push(path(`M0 ${f(a)} C45 ${f(a)} 55 ${f(b)} 100 ${f(b)} L100 ${f(b + h)} C55 ${f(b + h)} 45 ${f(a + h)} 0 ${f(a + h)} Z`, { fill: blocks[c][5], "fill-opacity": ".82" }));
          range(n).forEach((q) => { const o = h * (q + 0.5) / n; dots.push(path(`M${-((q * 5) % 7)} ${f(a + o)} C45 ${f(a + o)} 55 ${f(b + o)} 100 ${f(b + o)}`, { class: "dots", fill: "none", stroke: "#FFFFFF", "stroke-width": 3, "stroke-linecap": "round", "stroke-dasharray": "0 44", "vector-effect": "non-scaling-stroke" })); });
          y += h; arrive[c] += h;
        });
      });
      flow.replaceChildren(...ribbons, ...dots);
      chips.forEach(({ w, cells }, c) => {
        w.textContent = watts(sum[c]);
        const n = cells.length;
        cells.forEach((x, i) => { x.style.background = blocks[c][5]; x.style.opacity = c === 2 ? 0.3 : 0.16 + 0.84 * clamp((c ? 0.25 + sum[1] / 4 : sum[0] / 17) * (1.35 - 0.9 * ((i * 5) % n) / n)); });
      });
    };
  };
  const flow = $("#flow"), move = $("#move"), paintPage = makeFlow($("#jobs"), flow, $("#chips"), BLOCKS, ROW_H, 9.2, "mid");
  let moved = false, k = 0, moving = 0;
  const powerRows = () => ROWS.map((r, i) => (i ? r : [r[0], r[1], 10 * (1 - k), 0.2 * k, 0]));
  function renderPower() {
    const rows = powerRows(), chip = rows.reduce((s, r) => s + r[2] + r[3] + r[4], 0);
    set("macW", watts(chip + 8.2)); set("chipW", watts(chip));
    paintPage(rows);
  }
  move.addEventListener("click", () => {
    moved = !moved;
    const from = k, to = moved ? 1 : 0, t0 = performance.now();
    set("moveB", moved ? "Move Back" : "Move to Efficiency");
    set("moveT", moved ? "render is on the efficiency cores" : "render uses 10 W");
    set("moveD", moved ? "10 W → 0.2 W · works at 20% of its earlier speed" : "on the performance cores");
    cancelAnimationFrame(moving);
    const step = (now) => { const p = calm.matches ? 1 : clamp((now - t0) / 800); k = from + (to - from) * p * p * (3 - 2 * p); renderPower(); renderGlance(); if (p < 1) moving = requestAnimationFrame(step); };
    step(t0);
  });
  new IntersectionObserver(([e]) => flow.classList.toggle("off", !e.isIntersecting)).observe(flow);

  // ── Time travel: 450 samples, 2 s apart. Three samples are missing, and the tracks leave them blank.
  const N = 450, PEAK = 300, GAP = [180, 183], bump = (i) => Math.exp(-Math.pow(i - PEAK, 2) / 260);
  const CORES = range(16).map((c) => range(N).map((i) => {
    const n = 0.5 + 0.5 * Math.sin(i * 0.21 + c * 1.7) * Math.sin(i * 0.047 + c), b = bump(i);
    return Math.max(0.01, Math.min(1, c < 4 ? 0.2 + 0.26 * n + 0.3 * b : c < 10 ? 0.04 + 0.12 * n + 0.84 * b * (0.8 + 0.2 * Math.sin(c * 2.3 + i * 0.3)) : 0.06 + 0.16 * n + 0.6 * b * (0.7 + 0.3 * Math.sin(c * 1.9 + i * 0.5))));
  }));
  const avg = (a, b) => range(N).map((i) => { let s = 0; for (let c = a; c < b; c++) s += CORES[c][i]; return s / (b - a); });
  const eff = avg(0, 4), p1 = avg(4, 10), p2 = avg(10, 16), total = avg(0, 16), gpu = range(N).map((i) => clamp(0.14 + 0.05 * Math.sin(i * 0.13) + 0.22 * bump(i))), delay = range(N).map((i) => 0.06 + 0.02 * Math.abs(Math.sin(i * 0.7)));
  const TRACKS = [["Efficiency", eff, (i) => [pct0(eff[i]), "4 cores · " + hz(eff[i], 0)]], ["Performance 1", p1, (i) => [pct0(p1[i]), "6 cores · " + hz(p1[i], 1)]], ["Performance 2", p2, (i) => [pct0(p2[i]), "6 cores · " + hz(p2[i], 2)]],
    ["Total CPU", total, (i) => [pct1(total[i]), `User ${pct1(total[i] * 0.8)} · System ${pct1(total[i] * 0.2)}`]], ["GPU", gpu, (i) => [pct1(gpu[i]), ""], "#6F7A74"], ["Recorder delay", delay, () => ["4 ms", ""], "#6F7A74"]];
  const plots = $("#plots"), scrub = $("#scrub"), cursor = $("#line"), procs = $("#procs");
  const cells = TRACKS.map(([name, a, , color = "#0A6CFF"]) => {
    const row = el(`<div><div class="between"><b>${name}</b><b></b></div><span class="mid"></span></div>`), shape = document.createElementNS(SVG, "svg");
    $("#names").append(row);
    for (const [k, v] of [["viewBox", "0 0 449 100"], ["preserveAspectRatio", "none"], ["aria-hidden", "true"]]) shape.setAttribute(k, v);
    for (const [s, e] of [[0, GAP[0]], [GAP[1], N]]) {
      const pts = range(e - s).map((q) => s + q + " " + (96 - a[s + q] * 90).toFixed(1)).join(" L");
      shape.append(path(`M${s} 100 L${pts} L${e - 1} 100 Z`, { fill: color, "fill-opacity": ".16" }), path("M" + pts, { fill: "none", stroke: color, "stroke-width": 1.6, "vector-effect": "non-scaling-stroke" }));
    }
    plots.insertBefore(shape, cursor);
    return [$("b:last-child", row), row.lastElementChild];
  });
  const shades = ["", "", "", ""];
  CORES.forEach((row, c) => range(150).forEach((x) => { if (x !== 60) shades[band((row[x * 3] + row[x * 3 + 1] + row[x * 3 + 2]) / 3)] += `M${x} ${c}h.8v.75h-.8z`; }));
  $("#heat").append(...shades.map((d, i) => path(d, { fill: ["#E2ECFF", "#B5D0FF", "#6CA4FF", "#0A6CFF"][i] })));
  const PROCS = [["rustc", (h) => 0.4 + 31 * h, (h) => 380e6 + 900e6 * h, 48236, "Claude Code · api"], ["cargo", (h) => 0.2 + 6 * h, (h) => 120e6 + 220e6 * h, 48211, "Claude Code · api"], ["node", (h, s) => 1.1 + 0.4 * Math.sin(s * 0.5), () => 182e6, 47730, "Claude Code · api"],
    ["com.apple.WebKit.WebContent", (h, s) => 1.2 + 0.3 * Math.sin(s * 0.6), () => 533e6, 99626, ""], ["iTerm2", (h, s) => 1 + 0.2 * Math.sin(s * 0.4), () => 682e6, 15241, ""], ["claude 2.1.335", () => 0.3, () => 639e6, 38483, "Claude Code · billing"]];
  const stamp = (i) => { const s = 43715 + 2 * i; return Math.floor(s / 3600) + ":" + two(Math.floor(s / 60) % 60) + ":" + two(s % 60); };
  let sel = PEAK;
  function go(i) {
    i = Math.max(0, Math.min(N - 1, i));
    // As in the app, a missing sample has no reading of its own, so the cursor goes to the nearest one.
    if (i >= GAP[0] && i < GAP[1]) i = i > sel || (i === sel && i > GAP[0]) ? GAP[1] : GAP[0] - 1;
    sel = i;
    const h = bump(i), shown = PROCS.map((p) => [p, p[1](h, i)]).sort((a, b) => b[1] - a[1]), listed = shown.reduce((s, x) => s + x[1], 0), when = i === N - 1 ? "Live" : stamp(i);
    scrub.value = i;
    scrub.setAttribute("aria-valuetext", when);
    cursor.style.left = ((i + 0.5) / N * 100).toFixed(2) + "%";
    set("h-at", when); set("h-cpu", pct0(total[i])); set("h-sub", shown[0][0][0] + " leads measured CPU");
    set("h-listed", listed.toFixed(1) + "% of " + pct1(total[i])); set("h-rest", Math.max(0, total[i] * 100 - listed).toFixed(1) + "%");
    TRACKS.forEach(([, , at], t) => { const [v, s] = at(i); cells[t][0].textContent = v; cells[t][1].textContent = s; });
    procs.innerHTML = shown.map(([p, n]) => `<tr><td>${p[0]}</td><td class="r">${n.toFixed(1)}</td><td class="r">${bytes(p[2](h))}</td><td class="r">${p[3]}</td><td>${p[4]}</td></tr>`).join("");
  }
  scrub.addEventListener("input", () => go(Number(scrub.value)));
  $$("#steps button").forEach((b, i) => b.addEventListener("click", () => go([sel - 1, sel + 1, N - 1][i])));

  // ── The readings of the chip section: 10 real minutes, one point every 10 s, each on its own scale
  const TRACES = {"agentW":[0,1,0,0,0,1,0,2,3,2,0,0,1,4,4,3,6,4,8,2,4,10,11,14,7,6,4,2,3,2,3,3,8,3,2,3,3,15,93,4,16,37,35,59,57,34,43,26,3,3,5,7,10,7,3,6,12,17,10,2],"nj":[31,49,41,35,32,49,38,72,75,79,48,48,52,75,71,63,69,69,69,53,62,66,83,80,65,63,61,51,48,55,50,56,79,75,62,83,72,78,80,77,87,71,81,68,66,82,73,74,68,75,72,80,93,82,66,76,86,67,68,59],"pshare":[24,72,50,32,31,80,54,86,88,85,60,54,87,90,93,92,99,95,95,75,84,96,99,100,98,97,88,84,85,80,92,87,92,88,78,83,81,94,92,86,96,98,97,97,98,95,97,97,81,80,87,91,88,91,80,89,97,98,96,70],"stall":[34,29,27,23,22,25,23,25,19,21,26,26,22,21,18,21,20,22,22,19,20,21,20,18,23,22,22,26,22,23,23,23,13,16,12,16,11,11,14,12,13,11,11,13,11,14,9,10,10,10,13,11,13,11,11,11,11,12,12,9],"bw":[47,47,48,47,47,47,47,47,47,47,53,48,48,48,50,48,48,50,52,49,48,49,51,52,49,47,47,47,47,47,48,47,49,50,57,64,57,53,74,48,58,62,61,93,76,67,57,54,49,48,49,49,49,50,50,50,50,53,49,48],"gpumem":[60,60,64,62,58,62,61,58,60,61,71,69,69,67,70,67,67,70,76,74,71,76,66,70,74,69,72,69,64,63,70,67,74,74,77,88,93,79,70,74,88,80,83,88,75,75,72,74,75,73,74,75,74,74,75,74,75,74,74,73],"procs":[4,35,5,5,5,38,6,8,36,7,6,5,35,16,9,39,47,15,48,36,24,40,40,23,47,45,8,5,57,37,49,25,37,15,15,7,37,30,52,41,34,53,24,85,39,17,51,49,13,5,40,11,8,48,15,20,15,93,20,13],"tpm":[0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,2,3,5,6,9,10,11,11,12,12,13,14,14,15,17,19,20,20,20,20,22,31,39,39,40,46,46,47,47,47,54,54,52,51,49,48,48,47,61,62,62,92,93,92],"cache":[null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,67,77,85,88,89,91,91,92,92,92,93,93,93,94,94,95,95,95,95,95,95,95,95,95,95,95,95,96,96,96,96,96,96,96,96,96,96,96,97,97,97,97,97,97],"ept":[null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,93,83,46,45,30,34,35,40,42,44,44,43,41,41,36,33,35,35,35,35,33,26,34,34,36,36,39,45,52,56,51,54,53,53,52,52,53,53,43,42,42,31,30,31]};
  for (const box of $$("[data-trace]")) {
    const a = TRACES[box.dataset.trace], s = a.findIndex((x) => x !== null), shape = document.createElementNS(SVG, "svg");
    for (const [k, v] of [["viewBox", "0 0 59 100"], ["preserveAspectRatio", "none"], ["aria-hidden", "true"]]) shape.setAttribute(k, v);
    shape.append(path("M" + a.slice(s).map((x, i) => s + i + " " + (95 - x * 0.9).toFixed(1)).join(" L"), { fill: "none", stroke: "#A8E0BF", "stroke-width": 2, "stroke-linejoin": "round", "vector-effect": "non-scaling-stroke" }));
    box.append(shape);
  }

  // ── The live demo values. One step is one sample of 2 seconds.
  const [netD, netU] = $$("#net path"), burst = (q, period, sharp) => Math.pow(Math.max(0, Math.sin(q / period)), sharp);
  const dn = (q) => 0.01 + 0.99 * Math.min(1, burst(q, 21.7, 60) + 0.28 * burst(q, 9.1, 30) * (0.7 + noise(1, q)) + 0.06 * burst(q, 3.3, 8)), un = (q) => 0.015 + 0.985 * Math.min(1, burst(q + 10, 26.1, 60) + 0.3 * burst(q, 11.3, 24) * (0.7 + noise(2, q)) + 0.08 * burst(q, 4.1, 8));
  const half = (fn, dir) => "M0 50 " + range(M).map((j) => `L${j} ${(50 + dir * fn((((beat + j) % M) + M) % M) * 46).toFixed(1)}`).join(" ") + ` L${M - 1} 50 Z`;
  function renderLive() {
    const down = 60e3 + 40e3 * Math.abs(Math.sin(beat * 0.7)), up = 14e3 + 9e3 * Math.abs(Math.sin(beat * 0.5 + 1));
    set("down", "↓ " + bytes(down) + "/s"); set("up", "↑ " + bytes(up) + "/s"); set("ethDown", bytes(down - 2e3) + "/s"); set("ethUp", bytes(up - 200) + "/s");
    set("reads", (11 + 6 * Math.sin(beat * 0.8)).toFixed(1) + " MB/s"); set("writes", (1.6 + 0.9 * Math.sin(beat * 0.55 + 1)).toFixed(1) + " MB/s");
    set("gpu", pct1(0.188 + 0.02 * Math.sin(beat * 0.6)));
    netD.setAttribute("d", half(dn, -1)); netU.setAttribute("d", half(un, 1));
    renderCPU();
    renderGlance();
  }

  // ── The menu bar of the Mac, and the panel that hangs from it. Views, labels and graph styles follow Glance.swift.
  const bar = $("#menubar"), pinned = $("#pins"), glance = $("#glance"), GRAY = "#98989D", BLUE = "#5A93FF", GREEN = "#62C554";
  // An icon is cropped to its drawing, from x to x + w, so each one sits equally close to its number.
  const icon = (d, x = 2, w = 20) => `<svg class="ic" viewBox="${x} 0 ${w} 24" aria-hidden="true">${d}</svg>`;
  const ICONS = {
    wand: icon('<path d="M10 10L20.5 20.5M8.2 8.2l1.8 1.8M5 2.5v3M3.5 4h3M14 3v3M12.5 4.5h3M4 12v3M2.5 13.5h3"/>'), bolt: icon('<path fill="currentColor" d="M13.5 2.5L5 13.5h6L10 21.5l8.5-11h-6z"/>', 4, 15.5),
    chip: icon('<rect x="6" y="6" width="12" height="12" rx="1.5"/><path d="M9 2v4M15 2v4M9 18v4M15 18v4M2 9h4M2 15h4M18 9h4M18 15h4"/>', 1, 22), memory: icon('<rect x="3" y="7" width="18" height="10" rx="1.5"/><path d="M7 17v3M11 17v3M15 17v3M19 17v3M7 10v4M11 10v4M15 10v4"/>'),
    terminal: icon('<rect x="3" y="4" width="18" height="16" rx="2"/><path d="M7 9l3 3-3 3M12 15h5"/>'), disk: icon('<rect x="3" y="13" width="18" height="7" rx="2"/><path d="M5 13l3-8h8l3 8M7 16.5h.01"/>'), glass: icon('<path d="M6 3h12M6 21h12M7.5 3c0 5 4.5 6 4.500 9s-4.500 4-4.500 9M16.500 3c0 5-4.500 6-4.500 9s4.500 4 4.500 9"/>', 5, 14),
    leaf: icon('<path d="M4 5c7-2.500 16 0 15 9-4.500 6-15 4-15-9zM9 9.500c4 1.500 8 5 11.500 10.500"/>'),
  };
  // Gauges from wishes, with the real values of the chip section. The battery trace is the inverse of 5 minutes of agent watts.
  const WATTS = TRACES.agentW, HOURS5 = WATTS.map((_, i) => { const a = WATTS.slice(Math.max(0, i - 29), i + 1); return 1 / (6 + a.reduce((s, x) => s + x, 0) / a.length); }), tallest = Math.max(...HOURS5);
  const GAUGES = {
    battery: ["Agent-only battery life", "80.7 h", "A full battery divided by the watts of your agents", "wand", HOURS5.map((x) => (x / tallest) * 90)],
    ept: ["Energy per token", "8.9 mJ", "Energy that your agents use on this Mac for each token", "bolt", TRACES.ept],
    agentW: ["Agent power", "1.5 W", "Power of all agents, with all that they started", "bolt", TRACES.agentW, "Watts that my agents burn"],
    stall: ["Memory stall", "18%", "Part of their time awake that the performance cores wait for memory", "glass", TRACES.stall, "Time that the performance cores wait for memory"],
    nj: ["Energy per instruction", "0.32 nJ", "CPU energy per instruction of all agents, in nanojoules", "bolt", TRACES.nj, "Energy per instruction of my agents"],
    bw: ["Memory bandwidth", "≈ 18 GB/s", "Traffic of the unified memory, as an estimate", "memory", TRACES.bw, "Unified memory bandwidth"],
    pshare: ["Agents on P cores", "94%", "Part of the agents' instructions that ran on the performance cores", "chip", TRACES.pshare, "Agent work on the performance cores"],
    gpumem: ["GPU memory", "4.8 GB", "Unified memory that the GPU holds", "memory", TRACES.gpumem, "Memory that the GPU holds"],
    procs: ["New processes", "58/s", "Processes that start on the whole Mac", "terminal", TRACES.procs, "New processes per second"],
  };
  const DREAMS = ["Agent watts for each watt of Google Chrome", "Percent of my weekly Codex limit that is used"];
  const safe = (t) => t.replace(/[&<>"]/g, (c) => `&#${c.charCodeAt(0)};`);
  const real = (key, h) => { const a = GAUGES[key][4], s = a.findIndex((x) => x !== null), pts = a.slice(s).map((x, i) => s + i + " " + (95 - x * 0.9).toFixed(1)).join(" L"); return `<svg viewBox="0 0 59 100" preserveAspectRatio="none" style="height:${h}px" aria-hidden="true"><path d="M${s} 100 L${pts} L59 100 Z" fill="${BLUE}" fill-opacity=".3"/><path d="M${pts}" fill="none" stroke="${BLUE}" stroke-width="1.5" stroke-linejoin="round" vector-effect="non-scaling-stroke"/></svg>`; };

  // Building blocks of a view
  const title = (t, value, sub, live = true) => `<div class="between"><h3>${t}</h3><b class="total">${value}</b></div><div class="between sub"><span>${sub}</span>${live ? '<span class="live">Live</span>' : ""}</div>`;
  const v = (key) => `<span data-v="${key}"></span>`, stats = (list) => `<div class="stats">${list.map(([t, x]) => `<span>${t}<b>${x}</b></span>`).join("")}</div>`;
  const rows = (list) => list.map(([a, b, small]) => `<div class="app"><span>${a}${small ? ` <small>${small}</small>` : ""}</span><span>${b}</span></div>`).join("");
  const pairs = (head, list, last) => `<table class="pairs"><thead><tr><th scope="col">${head[0]}</th>${head.slice(1).map((t) => `<th scope="col">${t}</th>`).join("")}</tr></thead><tbody>${list.map((r) => `<tr>${r.map((c) => `<td>${c}</td>`).join("")}</tr>`).join("")}</tbody></table>${last || ""}`;
  const lanes = (list, h) => list.map(([t, x, inner]) => `<div class="lane"><span>${t}</span><b>${x}</b>${svg(M - 1, h, inner)}</div>`).join("");
  const wave = (f) => range(M).map((j) => clamp(f((((beat + j) % M) + M) % M)));
  const tinted = (a, color) => trace(a).replaceAll(BLUE, color);
  function stack(layers, h, label) {
    let base = range(M).map(() => 0);
    const y = (x) => (100 - x * 96).toFixed(1);
    return svg(M - 1, h, layers.map(([a, color, alpha = 0.85]) => {
      const top = a.map((x, j) => base[j] + x), d = "M" + top.map((x, j) => j + " " + y(x)).join(" L") + " L" + base.map((x, j) => j + " " + y(x)).reverse().join(" L") + " Z";
      base = top;
      return `<path d="${d}" fill="${color}" fill-opacity="${alpha}"/>`;
    }).join(""), label);
  }
  const mirror = (a, b, h, top, bottom) => `<div class="scaled">${svg(M - 1, h, `<path d="${half(a, -1)}" fill="${BLUE}"/><path d="${half(b, 1)}" fill="${GRAY}"/>`)}<span>${top}</span><span>${bottom}</span></div>`;
  const reads = (q) => 0.03 + 0.9 * burst(q, 13.7, 40) + 0.25 * burst(q + 4, 5.3, 20) * (0.7 + noise(3, q)), writes = (q) => 0.03 + 0.8 * burst(q + 20, 17.3, 40) + 0.3 * burst(q, 7.9, 20) * (0.7 + noise(4, q));
  const updown = [["Download", BLUE], ["Upload", GRAY]], FOLDERS = [["Library", 64.2, 1], ["Movies", 41, 0.8], [".codex", 23.5, 0.64], [".claude", 18.9, 0.5], ["Downloads", 12.6, 0.36]];
  const AGENTS = [["api", "Claude Code", "31 processes", "s0", "2.9 GB"], ["website", "Codex", "12 processes", "s4", "618 MB"], ["docs", "Claude Code", "11 processes", "0.3%", "632 MB"], ["billing", "Claude Code", "3 processes", "0.1%", "639 MB"]];
  const share = (x) => (x[0] === "s" ? v(x) : x);

  // Each view: its graph styles, the height that all of them share, the graph, its keys, and what is around it
  const VIEWS = {
    Power: {
      styles: [], h: 40, top: () => title("Power", v("macW"), `whole Mac · ${v("chipW")} of it in the CPU and GPU`) + '<div class="mini"><div></div><svg viewBox="0 0 100 228" preserveAspectRatio="none" aria-hidden="true"></svg><div class="chips"></div></div><p class="hush">Ribbon width shows watts</p>' +
        `<div class="moves">${ICONS.leaf}<span><b data-v="moveT"></b><span data-v="moveD"></span></span><button type="button" data-do="move" data-v="moveB"></button></div>`,
      graph: () => stack([[wave((q) => 0.03 + 0.01 * noise(7, q)), GRAY], [cpu.cl[0].map((x) => 0.02 + x * 0.06), GREEN], [cpu.tot.map((x) => 0.06 + x * 0.8), BLUE]], 40), keys: () => [["Performance", BLUE], ["Efficiency", GREEN], ["GPU", GRAY]], rest: () => "",
    },
    Agents: {
      styles: ["List", "Timeline"], h: 176, top: () => title("Agents", "4", v("agents")),
      graph: (s) => s ? lanes(AGENTS.map(([name, , , x], i) => [name, share(x), trace(i ? wave((q) => 0.05 + 0.7 * burst(q + i * 40, 9 + i * 4, 30) * (0.7 + noise(i, q))) : cpu.tot.map((x) => x * 0.9))]), 32)
        : AGENTS.map(([name, agent, n, x, held]) => `<div class="agent"><i></i><span>${name}<small>${agent} · Active · ${n}</small></span><span>${share(x)}<small>${held}</small></span></div>`).join(""),
      keys: (s) => (s ? [] : null), rest: () => "",
    },
    CPU: {
      styles: styles.map((b) => b.innerHTML), h: 172, top: () => title("CPU", v("cpu"), v("split")), graph: (s) => GRAPHS[s](cpu.L, cpu.tot, cpu.cl), keys: (s) => KEYS[s], from: (s) => (s === 1 ? "−60 s" : "−14 min"),
      rest: () => stats(KINDS.map((t, g) => [t, v("c" + g)])) + stats([["Busiest core", v("hot")], ["GPU", v("gpu")]]) + "<h4>Apps and agents, share of the whole Mac</h4>" + rows([["Claude Code", v("s0"), "api"], ["Safari", v("s1")], ["Google Chrome", v("s2"), "6 processes"], ["iTerm2", v("s3")], ["Codex", v("s4"), "website"], ["Others, system and short-lived", v("s5")]]),
    },
    Memory: {
      styles: ["Used", "Pressure", "Composition", "Swap"], h: 64, top: () => title("Memory", "58.2 GB", "used of 68.7 GB"),
      graph: (s) => { const drift = (q) => 0.004 * Math.sin(q / 23) + 0.004 * noise(5, q); return [
        () => svg(M - 1, 64, trace(wave((q) => 0.847 + drift(q)))), () => svg(M - 1, 64, trace(wave((q) => 0.38 + 4 * drift(q)))),
        () => stack([[wave((q) => 0.137 + drift(q) / 2), GRAY], [wave((q) => 0.416 + drift(q)), BLUE], [wave(() => 0.294), BLUE, 0.45]], 64), () => lanes([["Swap used", "2.1 GB", trace(wave(() => 0.9))], ["Swap-outs", "0/s", tinted(wave(() => 0), GRAY)]], 29)][s](); },
      keys: (s) => [[], [["Normal", BLUE], ["Warning", "#F0A33C"], ["Critical", "#EB5545"]], [["Active", BLUE], ["Wired", GRAY], ["Compressed", "#3C5890"]], []][s],
      rest: () => stats([["Pressure", "Normal · 38%"], ["Active", "28.6 GB"], ["Wired", "9.4 GB"], ["Compressed", "20.2 GB"]]) + stats([["Available", "10.5 GB"], ["Swap used", "2.1 GB"], ["Swap-outs", "0 pages/s"]]) + "<h4>Apps and agents</h4>" +
        rows([["Google Chrome", "4.1 GB", "6 processes"], ["Claude Code", "2.9 GB", "api"], ["Safari", "1.6 GB"], ["iTerm2", "682 MB"], ["Claude Code", "639 MB", "billing"], ["Other apps", "18.7 GB"]]),
    },
    Network: {
      styles: ["Throughput", "Links", "Processes"], h: 64, top: () => title("Network", v("down"), `${v("up")} · all links · default route Ethernet (en13)`),
      graph: (s) => [() => mirror(dn, un, 64, "↓ 12.7 MB/s", "↑ 1.2 MB/s"), () => lanes([["Wi-Fi", "↓ 2.0 KB/s", `<path d="${half((q) => 0.03 + 0.2 * burst(q, 6.1, 12), -1)}" fill="${BLUE}"/>`], ["Ethernet", "↓ " + VALUES.ethDown, `<path d="${half(dn, -1)}" fill="${BLUE}"/><path d="${half(un, 1)}" fill="${GRAY}"/>`]], 29),
        () => [["Safari", 31.6, 8.2, "↓ 31.6 KB/s"], ["node", 12.4, 3.1, "↓ 12.4 KB/s"], ["claude 2.1.335", 0.9, 6.1, "↑ 6.1 KB/s"]].map(([t, a, b, x]) => `<div class="traffic"><span>${t}</span><span><i style="width:${a / 0.398}%;background:${BLUE}"></i><i style="width:${b / 0.398}%;background:${GRAY}"></i></span><span>${x}</span></div>`).join("")][s](),
      keys: () => updown, from: (s) => (s === 2 ? "" : "−14 min"),
      rest: (s) => stats([["Received", "51.9 GB"], ["Sent", "19.4 GB"], ["Peak ↓", "12.7 MB/s"], ["Peak ↑", "1.2 MB/s"]]) + (s === 1 ? "" : pairs(["Links", "Down", "Up"], [["Wi-Fi (en0)", "2.0 KB/s", "200 B/s"], ["Ethernet (en13)", v("ethDown"), v("ethUp")]])) +
        (s === 2 ? "" : pairs(["Processes at " + opened, "Down", "Up"], [["Safari", "31.6 KB/s", "8.2 KB/s"], ["node <small>api</small>", "12.4 KB/s", "3.1 KB/s"], ["claude 2.1.335 <small>billing</small>", "895 B/s", "6.1 KB/s"], ["Everything else", "37.3 KB/s", "2.7 KB/s"], ["<b>Total</b>", "82.2 KB/s", "20.1 KB/s"]])) +
        pairs(["Open to other machines", "Ports"], [["rapportd", "63118, 50243, 50244"], ["ControlCenter", "7000, 5000"], ["node <small>api</small>", "5173"]], `<p class="hush">Firewall off · at ${opened} · 53 more listen only on this Mac</p>`),
    },
    "Disk Space": {
      styles: ["Activity", "Reads &amp; Writes", "Folders"], h: 64, top: (s) => title("Disk Space", "61.6 GB free", "of 995 GB on Macintosh HD") + (s === 2 ? "" : '<div class="full"><i></i></div><div class="between sub"><span>933 GB used</span><span>94% full</span></div>'),
      graph: (s) => [() => mirror(reads, writes, 64, "Reads 41.3 MB/s", "Writes 9.8 MB/s"), () => lanes([["Reads", VALUES.reads, trace(wave(reads))], ["Writes", VALUES.writes, tinted(wave(writes), GRAY)]], 29),
        () => `<div class="fold">${FOLDERS.map(([, n, a]) => `<i style="flex:${n};background:${BLUE};opacity:${a}"></i>`).join("")}<i style="flex:773;background:${GRAY}"></i><i style="flex:61.6"></i></div><div class="names2">${[...FOLDERS.map(([t, n, a]) => [t, n.toFixed(1) + " GB", `background:${BLUE};opacity:${a}`]), ["Everything else", "773 GB", "background:" + GRAY], ["Free", "61.6 GB", "box-shadow:inset 0 0 0 1px " + GRAY]].map(([t, x, c]) => `<span><i style="${c}"></i>${t}<b>${x}</b></span>`).join("")}</div>`][s](),
      keys: (s) => [[["Reads", BLUE], ["Writes", GRAY]], [], null][s], rest: () => stats([["Reads", v("reads")], ["Writes", v("writes")]]),
    },
  };
  const TABS = [["Power", "Power", v("macW")], ["Agents", "Agents", "4"], ["CPU", "CPU", v("cpu0")], ["Memory", "Memory", "58.2 GB"], ["Network", "Network", v("down")], ["Disk Space", "Disk", "61.6 GB free"], ["Wish", "Wish", ICONS.wand]];
  const READOUTS = {
    Power: () => [ICONS.bolt, VALUES.macW], Agents: () => [ICONS.terminal, "4"], Memory: () => [ICONS.memory, "58.2 GB"], "Disk Space": () => [ICONS.disk, "61.6 GB"],
    CPU: () => [`<svg class="cores" viewBox="0 0 48 12" aria-hidden="true"><path fill-opacity=".25" d="M0 0h48v12H0z"/><path d="${cpu.L.map((r, c) => { const h = Math.max(1, Math.round(r[M - 1] * 12)); return `M${c * 3} 12v-${h}h2v${h}z`; }).join("")}"/></svg>`, VALUES.cpu0],
    Network: () => ['<svg class="ic" viewBox="2 0 20 24" aria-hidden="true"><path d="M8 7l-5 5 5 5M16 7l5 5-5 5M8.500 12h.01M12 12h.01M15.500 12h.01"/></svg>', `<span class="rate">${VALUES.down}<br>${VALUES.up}</span>`],
  };
  const chosen = {}, GLANCE_FLOW = [["Performance", 0, 108, 12, 6, "#4A80F5"], ["Efficiency", 116, 62, 4, 4, GREEN], ["GPU", 186, 42, 1, 1, GRAY]];
  let pins = ["battery", "Power", "CPU", "Network"], tab = "CPU", from = null, opened = "", paintFlow = null, offer = "", made = null;

  function renderPins() {
    if ([...pinned.children].map((b) => b.dataset.key).join() !== pins.join()) pinned.replaceChildren(...pins.map((key) => {
      const b = pinned.querySelector(`[data-key="${key}"]`) || el(`<button type="button" aria-haspopup="dialog" aria-expanded="false" data-key="${key}"></button>`);
      return b;
    }));
    for (const b of pinned.children) {
      const key = b.dataset.key, [mark, value] = GAUGES[key] ? [ICONS[GAUGES[key][3]], GAUGES[key][1]] : READOUTS[key]();
      b.innerHTML = mark + (key === "CPU" ? `<b class="wide-value">${value}</b>` : key === "Network" ? value : `<b>${value}</b>`);
      b.setAttribute("aria-label", (GAUGES[key]?.[0] || key) + " " + value.replace(/<[^>]+>/g, " ").trim());
    }
  }
  function mount() {
    const s = chosen[tab] || 0, view = VIEWS[tab], gauge = GAUGES[tab], name = gauge?.[0] || tab;
    const body = gauge ? title(gauge[0], gauge[1], gauge[2]) + `<div class="graph" style="min-height:56px">${real(tab, 56)}</div>`
      : tab === "Wish" ? `<label class="field">${ICONS.wand}<input type="text" placeholder="What do you wish you could see?" aria-label="Your wish" autocomplete="off" spellcheck="false" maxlength="90"></label><div id="offer"></div>`
      : view.top(s) + (view.styles.length ? `<div class="styles" role="group" aria-label="Graph style">${view.styles.map((t, i) => `<button type="button" data-style="${i}" aria-pressed="${i === s}">${t}</button>`).join("")}</div>` : "") +
        `<div class="graph" style="min-height:${view.h}px"></div>` + (view.keys(s) ? `<div class="keys"><span>${view.from ? view.from(s) : "−14 min"}</span><span>${view.keys(s).map(([t, c]) => `<span>${c ? `<i style="background:${c}"></i>` : ""}${t}</span>`).join("")}</span><span>${view.from?.(s) === "" ? "" : "now"}</span></div>` : "") + view.rest(s);
    glance.innerHTML = `<div class="tabs"><div>${TABS.map(([key, t, x]) => `<button type="button" data-tab="${key}"${key === tab ? ' class="on" aria-current="true"' : ""}>${t}<b>${x}</b></button>`).join("")}</div></div><div class="in">${body}</div>` +
      `<div class="in menu">${tab !== "Wish" && !pins.includes(tab) ? `<button type="button" data-do="pin">Show ${name} in Menu Bar</button>` : ""}<a href="#history" data-do="close">Open GaugeMage</a><span class="dim" aria-disabled="true">Settings…</span><button type="button" data-do="close" class="between">Quit GaugeMage<span class="sub">Demo data</span></button></div>`;
    paintFlow = null;
    if (tab === "Power") { const [names, shape, cores] = $(".mini", glance).children; paintFlow = makeFlow(names, shape, cores, GLANCE_FLOW, range(6).map(() => 38), 3.5, "less"); }
    if (tab === "Wish") renderOffer();
    renderGlance();
    const strip = $(".tabs", glance), on = $(".on", strip);
    if (on) strip.scrollLeft = on.offsetLeft + on.offsetWidth - strip.clientWidth;
  }
  function renderGlance() {
    renderPins();
    if (glance.hidden) return;
    const view = VIEWS[tab], graph = $(".graph", glance);
    if (view) graph.innerHTML = view.graph(chosen[tab] || 0);
    if (paintFlow) { const all = powerRows(), rest = all.slice(5); paintFlow([...all.slice(0, 5), ["Everything else", "784 processes", ...[2, 3, 4].map((c) => rest.reduce((s, r) => s + r[c], 0))]]); }
    for (const x of $$("[data-v]", glance)) x.textContent = VALUES[x.dataset.v];
  }

  // The wish tab. Readings become gauges at once. Anything else needs the visitor's own agent, so the page says so.
  const wishRow = (act, mark, t, x) => `<button type="button" class="idea" ${act}>${ICONS[mark]}<span>${t}</span><span>${x}</span></button>`;
  const ask = (t, long) => wishRow(`data-ask="${safe(t)}"`, "wand", long ? `Ask Claude Code for “${safe(t)}”` : safe(t), "New spell");
  function renderOffer() {
    const words = offer.toLowerCase().split(/[^a-z0-9]+/).filter((w) => w.length > 2 && !/^(the|that|and|how|many|much|what|are|for|see|all|per|with|can)$/.test(w));
    const live = Object.entries(GAUGES).filter(([, g]) => g[5]), idea = ([key, g]) => wishRow(`data-made="${key}"`, g[3], g[5], g[1]);
    const book = ["battery", "ept", ...pins.filter((p) => GAUGES[p]?.[5])];
    $("input", glance).value = offer;
    $("#offer").innerHTML = made?.asked ? `<div class="stage"><h4>${safe(made.asked)}</h4><p>On your Mac, Claude Code writes this spell. You read it first, and it runs only if you cast it.</p></div><div class="between acts"><a class="go" href="#install" data-do="close">Install GaugeMage</a><button type="button" data-do="undo">Undo</button></div>`
      : made ? `<div class="stage"><h4>${GAUGES[made.key][0]}</h4><div><b>${GAUGES[made.key][1]}</b>${real(made.key, 44)}</div></div><div class="between acts"><label><input type="checkbox" data-show ${pins.includes(made.key) ? "checked" : ""}>Show in Menu Bar</label><button type="button" data-do="undo">Undo</button></div>`
      : offer.trim() ? live.filter(([, g]) => words.some((w) => (g[0] + " " + g[5]).toLowerCase().includes(w))).slice(0, 5).map(idea).join("") + ask(offer.trim(), true)
      : `<p class="say">Say it in your own words. If GaugeMage cannot measure it yet, Claude Code writes a spell that can.</p><h4>Your spellbook</h4>${book.map((key) => wishRow(`data-tab="${key}"`, GAUGES[key][3], GAUGES[key][0], GAUGES[key][1])).join("")}<h4>Live on this Mac</h4>${live.filter(([key]) => !book.includes(key)).slice(0, 3).map(idea).join("")}<h4>Or anything else, written by Claude Code</h4>${DREAMS.map((t) => ask(t)).join("")}`;
  }
  function hide(focus) {
    glance.hidden = true;
    const b = from;
    from = null;
    for (const x of pinned.children) x.setAttribute("aria-expanded", "false");
    if (focus) b?.focus();
  }
  function place() { const left = from.getBoundingClientRect().left; glance.style.left = Math.max(6, Math.min(left, bar.clientWidth - glance.offsetWidth - 6)) + "px"; }
  pinned.addEventListener("click", (e) => {
    const b = e.target.closest("button");
    if (!b) return;
    const same = from === b;
    if (from) hide();
    if (same) return;
    $("#hint")?.remove();
    from = b; tab = b.dataset.key; made = null; offer = "";
    opened = new Date().toTimeString().slice(0, 8);
    glance.hidden = false;
    b.setAttribute("aria-expanded", "true");
    mount();
    place();
    glance.scrollTop = 0;
  });
  glance.addEventListener("click", (e) => {
    const b = e.target.closest("button, a, [data-show]");
    if (!b) return;
    const d = b.dataset, again = (sel) => $(sel, glance)?.focus({ preventScroll: true });
    if (d.tab) { tab = d.tab; made = null; offer = ""; mount(); again(`[data-tab="${d.tab}"]`); }
    else if (d.style) { chosen[tab] = Number(d.style); mount(); again(`[data-style="${d.style}"]`); }
    else if (d.made) { made = { key: d.made }; offer = GAUGES[d.made][5]; renderOffer(); again("[data-show]"); }
    else if (d.ask) { made = { asked: d.ask }; offer = d.ask; renderOffer(); again(".go"); }
    else if (d.show !== undefined) { pins = pins.filter((p) => p !== made.key).concat(b.checked ? made.key : []); renderPins(); }
    else if (d.do === "undo") { pins = pins.filter((p) => p !== made.key); made = null; offer = ""; renderOffer(); renderPins(); again("input"); }
    else if (d.do === "pin") { pins = [...pins, tab]; mount(); again("[data-do=close]"); }
    else if (d.do === "move") move.click();
    else if (d.do === "close") hide(b.tagName === "BUTTON");
  });
  glance.addEventListener("input", (e) => { if (e.target.type === "text") { offer = e.target.value; made = null; const at = e.target.selectionStart; renderOffer(); e.target.setSelectionRange(at, at); } });
  glance.addEventListener("keydown", (e) => { if (e.key === "Enter" && e.target.type === "text" && offer.trim()) $("#offer .idea")?.click(); });
  addEventListener("keydown", (e) => { if (e.key === "Escape" && from) hide(true); });
  addEventListener("pointerdown", (e) => { if (from && !bar.contains(e.target)) hide(); });
  addEventListener("resize", () => { if (from) place(); });
  const tick = () => { const d = new Date(); $("#clock").textContent = d.toLocaleDateString("en-US", { weekday: "short", month: "short", day: "numeric" }).replace(",", "") + "  " + d.toLocaleTimeString("en-US", { hour: "numeric", minute: "2-digit" }); };
  tick();
  setInterval(tick, 5000);

  for (const [key, text] of [["moveT", "render uses 10 W"], ["moveD", "on the performance cores"], ["moveB", "Move to Efficiency"]]) set(key, text);
  pick(0);
  renderPower();
  go(PEAK);
  renderLive();
  setInterval(() => { if (!document.hidden && !calm.matches) { beat++; renderLive(); } }, 2000);
})();
