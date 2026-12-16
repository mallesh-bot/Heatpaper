// Heatpaper iPhone widget summary: https://heatpaper.pages.dev/api/widget/<key>
//
// The apps upload a small summary of the heatmap here (PUT) so the free Scriptable widget
// on an iPhone can draw it (GET). The key is a random 128-bit id made on the person's
// device; whoever has it can read or replace that one summary. Only the fields below are
// kept: goal dates, layout, colours, a 1-4 level per productive day, and today's counts.
// Never task names. Note titles only if the person turned on the notes widget (up to 12
// notes, short text). "Turn off" in the app deletes it (DELETE); unused ones go after 180 days.
//
// Storage: a Cloudflare D1 database bound to this Pages project as DB.

const KEY = /^[0-9a-f]{32}$/;
const DAY = /^\d{4}-\d{2}-\d{2}$/;
const MAX_BODY = 64 * 1024;
const MAX_DAYS = 3700; // about ten years of levels
const MAX_NOTES = 12;
const FORGET_AFTER_MS = 180 * 24 * 60 * 60 * 1000;

const HEADERS = {
  "content-type": "application/json; charset=utf-8",
  "cache-control": "no-store",
  "access-control-allow-origin": "*",
  "access-control-allow-methods": "GET, PUT, DELETE, OPTIONS",
  "access-control-allow-headers": "content-type",
};

const json = (body, status = 200) => new Response(JSON.stringify(body), { status, headers: HEADERS });

let tableReady = false;
async function table(db) {
  if (!tableReady) {
    await db
      .prepare("CREATE TABLE IF NOT EXISTS widgets (key TEXT PRIMARY KEY, data TEXT NOT NULL, updated INTEGER NOT NULL)")
      .run();
    tableReady = true;
  }
  return db;
}

const isColor = (v) => Number.isInteger(v) && v >= 0 && v <= 0xffffffff;
const isCount = (v) => Number.isInteger(v) && v >= 0 && v <= 1000;

/** Keeps only the summary fields; null if anything is malformed. */
export function clean(s) {
  if (!s || typeof s !== "object") return null;
  if (!DAY.test(s.start) || !DAY.test(s.end)) return null;
  if (s.layout !== "months" && s.layout !== "grid") return null;
  const c = s.colors;
  if (!c || typeof c !== "object") return null;
  const names = ["bg", "future", "missed", "filler", "label", "ring"];
  if (!names.every((n) => isColor(c[n]))) return null;
  if (!Array.isArray(c.shades) || c.shades.length !== 4 || !c.shades.every(isColor)) return null;
  const levels = {};
  const lv = s.levels && typeof s.levels === "object" ? Object.entries(s.levels) : [];
  if (lv.length > MAX_DAYS) return null;
  for (const [day, level] of lv) {
    if (!DAY.test(day) || !Number.isInteger(level) || level < 1 || level > 4) return null;
    levels[day] = level;
  }
  const out = {
    start: s.start,
    end: s.end,
    layout: s.layout,
    colors: Object.fromEntries([...names.map((n) => [n, c[n]]), ["shades", [...c.shades]]]),
    levels,
  };
  const t = s.today;
  if (t && DAY.test(t.date) && isCount(t.done) && isCount(t.total) && t.done <= t.total) {
    out.today = { date: t.date, done: t.done, total: t.total };
  }
  if (Array.isArray(s.notes)) {
    if (s.notes.length > MAX_NOTES * 2) return null;
    out.notes = [];
    for (const n of s.notes.slice(0, MAX_NOTES)) {
      if (!n || typeof n.t !== "string") return null;
      const note = { t: n.t.slice(0, 120) };
      if (typeof n.b === "string" && n.b) note.b = n.b.slice(0, 160);
      if (Number.isInteger(n.r) && n.r > 0) note.r = n.r;
      out.notes.push(note);
    }
  }
  return out;
}

export async function onRequest({ request, env, params }) {
  if (request.method === "OPTIONS") return new Response(null, { status: 204, headers: HEADERS });
  const key = String(params.key || "");
  if (!KEY.test(key)) return json({ error: "bad key" }, 400);
  if (!env.DB) return json({ error: "storage not set up" }, 503);
  const db = await table(env.DB);

  if (request.method === "GET") {
    const row = await db.prepare("SELECT data, updated FROM widgets WHERE key = ?1").bind(key).first();
    if (!row) return json({ error: "not found" }, 404);
    return json({ ...JSON.parse(row.data), updated: row.updated });
  }

  if (request.method === "PUT") {
    const text = await request.text();
    if (text.length > MAX_BODY) return json({ error: "too big" }, 413);
    let body;
    try {
      body = JSON.parse(text);
    } catch {
      return json({ error: "not json" }, 400);
    }
    const summary = clean(body);
    if (!summary) return json({ error: "not a heatmap summary" }, 400);
    const now = Date.now();
    await db
      .prepare(
        "INSERT INTO widgets (key, data, updated) VALUES (?1, ?2, ?3) " +
          "ON CONFLICT(key) DO UPDATE SET data = excluded.data, updated = excluded.updated",
      )
      .bind(key, JSON.stringify(summary), now)
      .run();
    if (Math.random() < 0.02) {
      await db.prepare("DELETE FROM widgets WHERE updated < ?1").bind(now - FORGET_AFTER_MS).run();
    }
    return json({ ok: true, updated: now });
  }

  if (request.method === "DELETE") {
    await db.prepare("DELETE FROM widgets WHERE key = ?1").bind(key).run();
    return json({ ok: true });
  }

  return json({ error: "method not allowed" }, 405);
}
