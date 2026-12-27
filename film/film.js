// A 10-second product film. It moves the windows of app.html into a scene.
// film.frame(t) draws one moment, and render.mjs calls it for each frame in order.
window.film = (() => {
  "use strict";
  const $ = (s, el = document) => el.querySelector(s), $$ = (s, el = document) => [...el.querySelectorAll(s)];
  const { clamp, smooth, watts } = Draw;
  const part = (t, a, b) => clamp((t - a) / (b - a));
  const out = (p) => 1 - Math.pow(1 - clamp(p), 4), back = (p) => { const q = clamp(p) - 1; return 1 + 2.1 * q ** 3 + 1.1 * q * q; };
  const both = (p) => { const q = clamp(p); return q < 0.5 ? 4 * q ** 3 : 1 - (-2 * q + 2) ** 3 / 2; };
  const mix = (a, b, p) => a + (b - a) * p;
  const set = (key, text) => { for (const el of $$(`[data-v="${key}"]`)) if (el.textContent !== text) el.textContent = text; };

  // ── The scene
  const WISH = "hours that a full battery runs only my agents", VALUE = "80.7 h";
  // Claude Code wrote this spell in 6.9 s, and it measured this value on an M4 Max.
  const SPELL = `/usr/bin/python3 -I - <<'EOF'
import glob, json, os, re, subprocess, sys, time
b = subprocess.check_output(['ioreg','-r','-d','1',
    '-w','0','-c','AppleSmartBattery'], text=True)
num = lambda k: int(re.search('"%s" *= *([0-9]+)' % k,
    b).group(1))
wh = num('AppleRawMaxCapacity') * num('Voltage') / 1e6
since = time.time() - 978307200 - 300
watts = []
files = sorted(glob.glob(os.path.expanduser('~/Library/
    Application Support/GaugeMage/History/*.jsonl')))
for path in files[-2:]:
    with open(path, 'rb') as f:`;
  const scene = document.createElement("div");
  scene.id = "film-scene";
  const icon = (id) => `<svg class="ic"><use href="#${id}"/></svg>`;
  scene.innerHTML = `<div id="screen"><div id="world"><div id="bar"></div>
      <div class="actor" id="a-power"></div><div class="actor" id="a-cpu"></div><div class="actor" id="a-disk"></div><div class="actor" id="a-net"></div>
      <div class="actor" id="a-wish"><div class="mac glass panel">
        <div class="wish-field">${icon("i-wand")}<span id="w-q" style="color:var(--m-txt)"></span></div>
        <div class="w-card"><canvas id="w-dust"></canvas><span class="w-name">Agent-only battery life</span><span class="w-note"></span></div>
        <div id="w-read" style="display:flex;flex-direction:column;gap:8px"><div class="w-title">${icon("i-wand")}Agent-only battery life</div><div class="w-code"></div>
          <div class="w-facts">Reads ~/Library/Application Support/GaugeMage/History<br>Stays off the network · Cannot change files or apps</div>
          <div class="w-foot"><span>Read it first. It runs only if you cast it.</span><b class="go" id="w-cast">Cast</b></div></div>
        <div id="w-made" class="w-foot"><span><i class="w-box" style="font-style:normal"></i>Show in Menu Bar</span><span><b>Float</b> <b>Open</b></span></div>
      </div></div>
      <svg id="pointer" viewBox="0 0 24 24"><path d="M3 1v17.2l4.2-3.7 2.9 6.6 3-1.3-2.900-6.500h5.600z" fill="#000" stroke="#fff" stroke-width="1.500" stroke-linejoin="round"/></svg>
    </div></div>
    <div id="cap"></div><div id="mark"><img src="../site/media/gauge.png" alt="">GaugeMage</div>
    <div id="end"><canvas></canvas><div class="e-name">GaugeMage</div><div class="e-line">The Hacker's Mac System Monitor</div><div class="e-free">Free and open source.<b>gaugemage.app</b></div></div>`;
  document.body.append(scene);
  const A = { power: $("#a-power"), cpu: $("#a-cpu"), net: $("#a-net"), disk: $("#a-disk"), wish: $("#a-wish") };
  const world = $("#world"), cap = $("#cap"), pointer = $("#pointer"), end = $("#end"), strip = $(".strip"), fresh = $("#strip-new");
  for (const [name, fit] of [["power", "power"], ["cpu", "hist"], ["net", "net"], ["disk", "disk"]]) A[name].append($(`[data-fit="${fit}"]`));
  $("#bar").append(strip);
  $("span", fresh).textContent = VALUE;
  fresh.hidden = false;
  // The place and the scale of each part on the screen.
  const PLACE = { power: [164, 76, 1.254], cpu: [164, 76, 1.254], disk: [250, 46, 1.6], net: [918, 46, 1.6], wish: [564, 46, 1.7] };
  for (const [name, [x, y, z]] of Object.entries(PLACE)) Object.assign(A[name].style, { left: x + "px", top: y + "px", transformOrigin: "50% 0", zoom: 1 }), (A[name].firstElementChild.style.zoom = z);

  const at = (el, fx = 0.5, fy = 0.5) => {
    // The center of an element, in the coordinates of the world.
    const r = el.getBoundingClientRect(), w = world.getBoundingClientRect(), k = w.width / 1808;
    return [(r.left + r.width * fx - w.left) / k, (r.top + r.height * fy - w.top) / k];
  };
  const show = (el, alpha, move = "none") => { el.style.visibility = alpha <= 0.002 ? "hidden" : "visible"; el.style.opacity = alpha; el.style.transform = move; };

  // ── Beats
  const T = { click: 1.2, cpu: 2.55, grab: 2.82, spike: 3.62, net: 4.72, disk: 4.98, wish: 6.42, typed: 7.0, spell: 7.42, cast: 7.72, made: 8.2, end: 8.72 };
  const CAPTIONS = [[-1, "See where every watt goes."], [T.click + 0.12, "One click. <em>10 W → <span id=\"now\">10 W</span></em> <small>at 20% speed</small>"], [T.cpu, "Go back to the spike."], [T.spike + 0.12, "Find what caused it."],
    [T.net, "What is open? What is full?"], [T.wish, "Missing a gauge? <em>Wish for it.</em>"], [T.end, ""]];
  // Camera: time, center x and y in the world, zoom.
  const SHOTS = [[0, 904, 445, 1], [0.35, 904, 445, 1], [1.15, 960, 480, 1.12], [1.35, 960, 480, 1.12], [2.0, 1022, 335, 1.42], [2.3, 1022, 335, 1.42], [2.62, 904, 445, 1], [2.9, 904, 445, 1], [3.6, 1010, 440, 1.14],
    [4.12, 880, 850, 1.75], [4.6, 880, 850, 1.75], [4.8, 904, 445, 1], [5.35, 904, 445, 1.0], [5.95, 1160, 860, 1.42], [6.32, 1160, 860, 1.42], [6.55, 904, 270, 1.5], [7.04, 904, 270, 1.5], [7.34, 904, 445, 1], [7.74, 904, 445, 1], [8.06, 904, 250, 1.62], [8.28, 904, 250, 1.62], [8.52, 1130, 300, 1.3], [10, 1130, 300, 1.3]];
  function camera(t) {
    let i = 0;
    while (i < SHOTS.length - 2 && t >= SHOTS[i + 1][0]) i++;
    const [a, x1, y1, z1] = SHOTS[i], [b, x2, y2, z2] = SHOTS[i + 1], p = both(part(t, a, b)), z = mix(z1, z2, p);
    // The world never shows its edge.
    const x = clamp(904 - mix(x1, x2, p) * z, 1808 - 1808 * z, 0), y = clamp(445 - mix(y1, y2, p) * z, 1000 - 1400 * z, 0);
    world.style.transform = `translate(${x}px, ${y}px) scale(${z})`;
  }

  // ── Power
  const flowC = $("#flow"), moveB = $("#move"), flow = new Draw.Flow();
  let clock = 0;
  function power(t) {
    if (t > T.cpu + 0.1) return;
    while (clock < t - 1e-6) { if (!flow.held && clock >= T.click) flow.move(true); flow.step(Math.min(1 / 240, t - clock)); clock += Math.min(1 / 240, t - clock); }
    const w = flowC.clientWidth, h = flowC.clientHeight, k = 2.6;
    flowC.width = w * k; flowC.height = h * k;
    const c = flowC.getContext("2d");
    c.setTransform(k, 0, 0, k, 20 * k, 14 * k);
    flow.draw(c, w - 40, h - 28);
    const r = flow.rows[0], chip = flow.sum("p") + flow.sum("e") + flow.sum("g");
    set("chipW", watts(chip)); set("macW", watts(chip + 8.2));
    const on = t >= T.click + 0.05;
    set("moveT", on ? "render is on the efficiency cores" : "render uses 10 W");
    set("moveD", on ? "10 W → 0.2 W · works at 20% of its earlier speed" : "on the performance cores");
    moveB.textContent = on ? "Move Back" : "Move to Efficiency";
    set("flowSub", (on ? "Claude Code in api" : "render") + " uses the most power");
    $("#move-leaf").classList.toggle("on", on);
    if ($("#now")) $("#now").textContent = watts(r.p + r.e);
  }

  // ── Time travel
  const line = $("[data-cursor]");
  function rewind(t) {
    if (t < T.cpu - 0.1 || t > T.net + 0.3) return;
    const sel = Math.round(mix(449, 300, both(part(t, T.grab, T.spike))));
    Draw.go(sel);
    const row = $$("#a-cpu *").find((el) => el.children.length === 0 && el.textContent === "rustc")?.parentElement;
    row?.classList.toggle("ring", t > T.spike + 0.3);
  }

  // ── The wish
  const card = $("#w-dust"), codeBox = $(".w-code"), wName = $(".w-name"), wNote = $(".w-note");
  function wish(t) {
    if (t < T.wish - 0.1) return;
    $("#w-q").textContent = WISH.slice(0, Math.round(WISH.length * part(t, T.wish + 0.14, T.typed))) + (t < T.typed ? "|" : "");
    const read = t >= T.spell - 0.18 && t < T.cast + 0.06, made = t >= T.cast + 0.06;
    $("#w-read").style.display = read ? "flex" : "none";
    $("#w-made").style.display = made ? "flex" : "none";
    codeBox.textContent = SPELL.slice(0, Math.round(SPELL.length * part(t, T.spell - 0.18, T.spell + 0.14)));
    wNote.textContent = t > T.typed && t < T.spell - 0.18 ? "Claude Code writes your spell…" : "";
    wName.style.visibility = made ? "visible" : "hidden";
    const box = $(".w-box"), tick = t > T.made + 0.12;
    box.classList.toggle("on", tick); box.textContent = tick ? "✓" : "";
    const w = card.clientWidth, h = card.clientHeight, k = 3.2;
    card.width = w * k; card.height = h * k;
    const c = card.getContext("2d");
    c.scale(k, k);
    const form = made ? { text: VALUE, font: '700 46px "STK Bureau Sans"', x: 12, y: 68, age: (t - T.cast - 0.06) * 2.6 } : null;
    if (t > T.typed - 0.1) Draw.dust(c, w, h, t * 2.4, { form, loose: 190, count: 900, size: 1, tint: "#3D8BFF", fade: part(t, T.typed - 0.1, T.typed + 0.1) });
    if (t > T.made) {
      // The first points of the new gauge.
      c.strokeStyle = "#0A84FF"; c.lineWidth = 1.6; c.beginPath();
      for (let i = 0; i <= 40 * part(t, T.made, T.made + 0.5); i++) c.lineTo(w * 0.46 + i * w * 0.013, 84 - 15 * Math.abs(Math.sin(i * 0.7)) - 9 * Math.abs(Math.sin(i * 0.31)));
      c.stroke();
    }
  }

  // ── The pointer: time, target, and a press at that time
  function cursor(t) {
    const from = (x, y) => [x, y], points = [];
    const go = (time, spot) => points.push([time, spot]);
    if (t < 2.0) { go(0.3, from(1180, 700)); go(1.1, at(moveB, 0.7, 0.6)); go(2.0, at(moveB, 0.7, 0.6)); }
    else if (t < T.net) {
      const cpuItem = $$("#a-power .side-i")[2], head = at(line, 0.5, 0.5);
      go(2.0, at(moveB, 0.7, 0.6)); go(T.cpu - 0.03, at(t < T.cpu ? cpuItem : $$("#a-cpu .side-i")[2], 0.4, 0.6));
      go(T.cpu + 0.05, at($$("#a-cpu .side-i")[2], 0.4, 0.6)); go(T.grab, [head[0], head[1] + 30]); go(T.net, [head[0], head[1] + 30]);
    } else if (t > T.cast - 0.45 && t < T.cast + 0.4) { go(T.cast - 0.4, from(1330, 1000)); go(T.cast - 0.06, at($("#w-read").style.display === "none" ? $("#w-made") : $("#w-cast"), 0.5, 0.6)); go(T.cast + 0.4, points.at(-1)[1]); }
    if (!points.length) return show(pointer, 0);
    let i = 0;
    while (i < points.length - 2 && t >= points[i + 1][0]) i++;
    const [a, p1] = points[i], [b, p2] = points[i + 1], p = both(part(t, a, b));
    const press = Math.max(...[T.click, T.cpu, T.cast].map((c) => part(t, c - 0.07, c - 0.01) * (1 - part(t, c + 0.03, c + 0.13))), t > T.grab && t < T.spike + 0.1 ? 0.7 : 0);
    const alpha = t < 2.1 ? part(t, 0.3, 0.45) : t < T.net ? 1 - part(t, T.spike + 0.12, T.spike + 0.3) : part(t, T.cast - 0.4, T.cast - 0.3) * (1 - part(t, T.cast + 0.05, T.cast + 0.15));
    show(pointer, alpha, `translate(${mix(p1[0], p2[0], p) - 6}px, ${mix(p1[1], p2[1], p) - 3}px) scale(${1 - 0.16 * press})`);
    pointer.style.transformOrigin = "7px 4px";
    moveB.style.filter = Math.abs(t - T.click) < 0.07 ? "brightness(1.5)" : "";
    $("#w-cast").style.filter = Math.abs(t - T.cast) < 0.06 ? "brightness(1.5)" : "";
  }

  // ── The end: the battery bars of the site. The height is the charge that is left, and the color is the time of day.
  const SKY = [[0, [36, 66, 84]], [4.5, [50, 72, 104]], [6, [214, 96, 62]], [7.5, [246, 158, 74]], [10, [255, 220, 150]], [13, [255, 244, 214]], [16, [255, 214, 132]], [18, [244, 138, 62]], [19.3, [196, 78, 78]], [20.6, [98, 66, 110]], [22, [46, 66, 98]], [24, [36, 66, 84]]];
  function sky(grown) {
    const [c, w, h] = Draw.context($("#end canvas")), pitch = 7.5, n = w / pitch;
    for (let i = 0; i < n; i++) {
      const f = (i + 0.5) / n, rise = out((grown * 1.18 - f) / 0.18), d = (f * 80.7 + 6) % 24;
      if (!rise) continue;
      let k = 1;
      while (SKY[k][0] < d) k++;
      const [a, x] = SKY[k - 1], [b, y] = SKY[k], rgb = x.map((v, q) => Math.round(mix(v, y[q], (d - a) / (b - a)))).join(","), tall = Math.max(4, (h - 10) * (1 - f) * rise), paint = c.createLinearGradient(0, h - tall, 0, h);
      paint.addColorStop(0, `rgba(${rgb},1)`); paint.addColorStop(0.35, `rgba(${rgb},.86)`); paint.addColorStop(1, `rgba(${rgb},.3)`);
      c.fillStyle = paint;
      c.beginPath();
      c.roundRect(i * pitch, h - tall, pitch * 0.62, tall + 6, pitch * 0.31);
      c.fill();
    }
  }

  function frame(t) {
    Draw.live(Math.floor(t * 3) + 20);
    power(t);
    rewind(t);
    wish(t);
    // The window: Power first, then CPU in the same place. It then drops away for the panels.
    const leave = both(part(t, T.net - 0.12, T.net + 0.2)), swap = t >= T.cpu;
    show(A.power, swap ? 0 : 1);
    show(A.cpu, swap ? 1 - leave : 0, `translateY(${900 * leave}px) scale(${1 - 0.06 * leave})`);
    const drop = (name, a, b) => { const p = back(part(t, a, a + 0.36)), q = smooth(part(t, b - 0.12, b + 0.06)); show(A[name], part(t, a, a + 0.1) * (1 - q), `translateY(${-90 * (1 - p)}px) scale(${mix(0.86, 1, p) - 0.05 * q})`); };
    $$("#a-net .ports > div")[3].classList.toggle("ring", t > 5.7);
    drop("net", T.net + 0.06, T.wish);
    drop("disk", T.disk + 0.06, T.wish);
    drop("wish", T.wish + 0.04, 99);
    camera(t);
    const born = part(t, T.made + 0.16, T.made + 0.2), pop = back(part(t, T.made + 0.16, T.made + 0.5));
    fresh.style.display = born ? "" : "none";
    fresh.style.transform = `scale(${mix(3.2, 1.3, pop)})`;
    fresh.style.transformOrigin = "100% 0";
    fresh.style.marginRight = "8px";
    cursor(t);
    // Captions rise in and leave quickly.
    let n = 0;
    while (n < CAPTIONS.length - 1 && t >= CAPTIONS[n + 1][0]) n++;
    if (cap.dataset.n !== String(n)) { cap.dataset.n = n; cap.innerHTML = CAPTIONS[n][1]; }
    const inn = n ? out(part(t, CAPTIONS[n][0], CAPTIONS[n][0] + 0.3)) : 1, off = n < CAPTIONS.length - 1 ? part(t, CAPTIONS[n + 1][0] - 0.09, CAPTIONS[n + 1][0]) : 0;
    show(cap, inn * (1 - off), `translateY(${34 * (1 - inn) - 20 * off}px)`);
    if ($("#now")) $("#now").textContent = watts(flow.rows[0].p + flow.rows[0].e);
    // The end: the screen steps back, and the name takes its place.
    const last = both(part(t, T.end - 0.12, T.end + 0.3));
    show($("#screen"), 1 - last, `scale(${1 - 0.12 * last})`);
    show($("#mark"), 1 - last);
    show(end, t > T.end - 0.05 ? 1 : 0);
    if (t > T.end - 0.05) {
      $$("#end > div").forEach((el, i) => { const p = out(part(t, T.end + i * 0.1, T.end + 0.42 + i * 0.1)); show(el, p, `translateY(${44 * (1 - p)}px)`); });
      sky(both(part(t, T.end - 0.05, T.end + 0.85)));
    }
  }
  return { length: 10, frame, ready: document.fonts.ready };
})();
