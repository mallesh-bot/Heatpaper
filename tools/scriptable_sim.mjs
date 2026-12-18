// Runs the iPhone widget (assets/scriptable_widget.js + docs/widget.js) in a fake Scriptable
// on this computer: every widget size, both layouts, the notes widget, offline and first run.
// Usage: node tools/scriptable_sim.mjs        (exits 1 if any case fails)
// shortcut: fakes Scriptable's API and checks it runs and draws inside the canvas; it can't
// show pixels or iOS's refresh timing, so still look at a real iPhone before a big change.
import { readFileSync } from "node:fs";
import vm from "node:vm";

const root = new URL("..", import.meta.url);
const loader = readFileSync(new URL("assets/scriptable_widget.js", root), "utf8");
const widgetCode = readFileSync(new URL("docs/widget.js", root), "utf8");
const KEY = "0123456789abcdef0123456789abcdef";

const day = (d) => d.toISOString().slice(0, 10);
const today = new Date();
const levels = {};
for (let i = 1; i < 60; i += 2) levels[day(new Date(today.getTime() - i * 86400000))] = 1 + (i % 4);
const summary = (layout) => ({
  start: day(new Date(today.getTime() - 90 * 86400000)),
  end: day(new Date(today.getTime() + 90 * 86400000)),
  layout,
  colors: { bg: 0xff0d1117, future: 0xff161b22, missed: 0xff000000, filler: 0xff0d1117, label: 0xffc9d1d9, ring: 0xffffffff, shades: [0xff0e4429, 0xff006d32, 0xff26a641, 0xff39d353] },
  levels,
  today: { date: day(today), done: 2, total: 5 },
  notes: [{ t: "Trip to Goa", b: "Pack bags, book cab" }, { t: "Call mum", r: Date.now() + 3600000 }],
  updated: Date.now(),
});

function run({ family, param = "", layout = "months", net = "ok", api = 200, files = {} }) {
  const log = { widgets: [], errors: [], outOfBounds: 0 };
  // Any Scriptable object: methods record nothing and return another object, properties can be set.
  const thing = (extra = {}) =>
    new Proxy(extra, {
      get: (t, k) => (k in t ? t[k] : k === "then" ? undefined : () => thing()),
      set: (t, k, v) => ((t[k] = v), true),
    });
  class Rect { constructor(x, y, w, h) { Object.assign(this, { x, y, width: w, height: h, minX: x, minY: y, maxX: x + w, maxY: y + h }); } }
  class DrawContext {
    constructor() {
      this.size = { width: 0, height: 0 };
      return thing(Object.assign(this, {
        fillRect: (r) => this.check(r),
        // text boxes are padded wider on purpose (left-aligned text): only where they start matters
        drawTextInRect: (_, r) => this.check(new Rect(r.x, r.y, 1, 1)),
        check: (r) => {
          const { width: W, height: H } = this.size;
          if (r.x < -0.5 || r.y < -0.5 || r.x + r.width > W + 0.5 || r.y + r.height > H + 0.5) { log.outOfBounds++; if (process.env.DEBUG) console.log("  out:", JSON.stringify(r), W, H, new Error().stack.split("\n")[3]); }
        },
      }));
    }
  }
  class Request {
    constructor(url) { this.url = url; this.response = {}; }
    async fetch() {
      if (net === "off") throw new Error("offline");
      if (this.url.endsWith("/widget.js")) { this.response.statusCode = 200; return widgetCode; }
      if (this.url.endsWith("/api/widget/" + KEY)) {
        this.response.statusCode = api;
        return api === 200 ? JSON.stringify(summary(layout)) : '{"error":"not found"}';
      }
      throw new Error("unexpected URL " + this.url);
    }
    async loadString() { return this.fetch(); }
    async loadJSON() { return JSON.parse(await this.fetch()); }
  }
  const fm = {
    joinPath: (a, b) => a + "/" + b,
    libraryDirectory: () => "/lib",
    documentsDirectory: () => "/docs",
    fileExists: (p) => p in files,
    readString: (p) => files[p],
    writeString: (p, s) => { files[p] = s; },
  };
  const ctx = {
    console,
    KEY_UNUSED: KEY,
    FileManager: { local: () => fm, iCloud: () => fm },
    Request, Rect, DrawContext,
    ListWidget: class { constructor() { return thing({ kind: "ListWidget" }); } },
    Color: class { constructor(hex, a = 1) { this.hex = hex; this.alpha = a; } static white() { return new this("#fff"); } static black() { return new this("#000"); } static clear() { return new this("#000", 0); } },
    Font: new Proxy({}, { get: () => (size) => ({ size }) }),
    Path: class { constructor() { return thing(); } },
    Point: class { constructor(x, y) { Object.assign(this, { x, y }); } },
    Size: class { constructor(width, height) { Object.assign(this, { width, height }); } },
    DateFormatter: class { constructor() { return thing({ string: (d) => d.toTimeString().slice(0, 5) }); } },
    Device: thing({ screenScale: () => 3, locale: () => "en_GB" }),
    config: { widgetFamily: family, runsInWidget: true },
    args: { widgetParameter: param },
    Script: { setWidget: (w) => log.widgets.push(w), complete: () => {} },
  };
  const code = `(async () => {\n${loader.replace("__HEATPAPER_KEY__", KEY)}\n})()`;
  return vm.runInNewContext(code, ctx, { filename: "scriptable_widget.js" })
    .catch((e) => log.errors.push(e.stack || String(e)))
    .then(() => ({ log, files }));
}

const families = ["small", "medium", "large", "extraLarge", "accessoryRectangular", "accessoryCircular", "accessoryInline"];
const cases = [];
for (const family of families)
  for (const layout of ["months", "grid"])
    for (const param of ["", "notes"]) cases.push({ name: `${family} ${layout} ${param || "tracker"}`, opts: { family, layout, param } });
cases.push({ name: "summary not uploaded yet (404)", opts: { family: "medium", api: 404 } });
cases.push({ name: "first run with no internet", opts: { family: "small", net: "off" }, expectText: true });

let failed = 0;
for (const c of cases) {
  const { log } = await run(c.opts);
  const ok = log.errors.length === 0 && log.widgets.length === 1 && log.outOfBounds === 0;
  if (!ok) failed++;
  console.log(`${ok ? "ok  " : "FAIL"} ${c.name}${log.errors.length ? "\n     " + log.errors[0] : ""}${log.outOfBounds ? ` (${log.outOfBounds} shapes outside the canvas)` : ""}${log.widgets.length !== 1 ? ` (widgets set: ${log.widgets.length})` : ""}`);
}

// Self-update: online run saves the code; an offline run later still draws from that copy.
{
  const files = {};
  await run({ family: "large", files });
  const savedOk = Object.keys(files).some((p) => p.endsWith("heatpaper-widget-code.js"));
  const { log } = await run({ family: "large", net: "off", files });
  const ok = savedOk && log.errors.length === 0 && log.widgets.length === 1;
  if (!ok) failed++;
  console.log(`${ok ? "ok  " : "FAIL"} offline after one online run uses the saved code`);
}

console.log(failed ? `\n${failed} failed` : "\nall passed");
process.exit(failed ? 1 : 0);
