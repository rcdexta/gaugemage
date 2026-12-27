// Films app.html: film.js moves its windows into a scene.
// The video:       node film/render.mjs .build/film/gaugemage-film.mp4
// Single frames:   node film/render.mjs --stills <folder> 0 1.8 2.9
// It needs Google Chrome, and ffmpeg for the video.
import { spawn } from "node:child_process";
import { mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

const args = process.argv.slice(2), FPS = 60, BLUR = 4, page = new URL("app.html", import.meta.url);
const chrome = spawn("/Applications/Google Chrome.app/Contents/MacOS/Google Chrome", ["--headless=new", "--remote-debugging-port=0",
  `--user-data-dir=${mkdtempSync(join(tmpdir(), "gaugemage-film-"))}`, "--allow-file-access-from-files", "--force-color-profile=srgb", "--hide-scrollbars", "about:blank"], { stdio: ["ignore", "ignore", "pipe"] });
const address = await new Promise((found) => { let log = ""; chrome.stderr.on("data", (d) => { log += d; const m = log.match(/ws:\/\/\S+/); if (m) found(m[0]); }); });
const tab = (await (await fetch(`http://127.0.0.1:${new URL(address).port}/json`)).json()).find((t) => t.type === "page");
const socket = new WebSocket(tab.webSocketDebuggerUrl), waiting = new Map();
await new Promise((open) => (socket.onopen = open));
socket.onmessage = (e) => { const m = JSON.parse(e.data); waiting.get(m.id)?.(m); waiting.delete(m.id); };
let last = 0;
const send = (method, params) => new Promise((done) => { waiting.set(++last, done); socket.send(JSON.stringify({ id: last, method, params })); });
const run = async (expression) => {
  const { result } = await send("Runtime.evaluate", { expression, awaitPromise: true, returnByValue: true });
  if (result.exceptionDetails) { chrome.kill(); throw new Error(result.exceptionDetails.exception?.description || "The page failed."); }
  return result.result.value;
};
await send("Page.enable");
await send("Emulation.setDeviceMetricsOverride", { width: 1920, height: 1080, deviceScaleFactor: 1, mobile: false });
await send("Page.navigate", { url: page.href });
await new Promise((r) => setTimeout(r, 1500));
await run("film.ready.then(() => 1)");
const shot = async (t) => {
  await run(`film.frame(${t})`);
  return Buffer.from((await send("Page.captureScreenshot", { format: "png", optimizeForSpeed: true })).result.data, "base64");
};

if (args[0] === "--stills") {
  for (const t of args.slice(2)) writeFileSync(join(args[1], `film-${Number(t).toFixed(2)}.png`), await shot(Number(t)));
} else {
  const video = spawn("ffmpeg", ["-y", "-loglevel", "error", "-f", "image2pipe", "-framerate", String(FPS * BLUR), "-c:v", "png", "-i", "-",
    "-vf", `tmix=frames=${BLUR},select='eq(mod(n,${BLUR}),${BLUR - 1})',setpts=N/(${FPS}*TB),scale=out_color_matrix=bt709:out_range=tv,format=yuv420p`, "-c:v", "libx264", "-preset", "slow", "-r", String(FPS), "-crf", "15", "-profile:v", "high",
    "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709", "-movflags", "+faststart", args[0]], { stdio: ["pipe", "inherit", "inherit"] });
  const ended = new Promise((r) => video.on("close", r));
  // The shutter is open for half of each frame, in BLUR samples, so fast moves blur as they do in a camera.
  const frames = FPS * BLUR * (await run("film.length"));
  for (let i = 0; i < frames; i++) if (!video.stdin.write(await shot((Math.floor(i / BLUR) + ((i % BLUR) / BLUR) * 0.5) / FPS))) await new Promise((r) => video.stdin.once("drain", r));
  video.stdin.end();
  if (await ended) process.exitCode = 1;
}
socket.close();
chrome.kill();
