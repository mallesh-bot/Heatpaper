// Tests functions/api/widget/[key].js with an in-memory stand-in for Cloudflare D1.
//   node tools/widget_api_test.mjs
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";

// Cloudflare treats functions/ as ES modules; load it the same way here.
const src = await readFile(new URL("../functions/api/widget/[key].js", import.meta.url), "utf8");
const { onRequest, clean } = await import("data:text/javascript," + encodeURIComponent(src));

/** Just enough of D1 for the endpoint: one table, keyed rows. */
function fakeD1() {
  const rows = new Map();
  return {
    rows,
    prepare(sql) {
      let args = [];
      const stmt = {
        bind(...a) {
          args = a;
          return stmt;
        },
        async run() {
          if (sql.startsWith("CREATE")) return {};
          if (sql.startsWith("INSERT")) rows.set(args[0], { data: args[1], updated: args[2] });
          else if (sql.startsWith("DELETE FROM widgets WHERE key")) rows.delete(args[0]);
          else if (sql.startsWith("DELETE FROM widgets WHERE updated"))
            for (const [k, r] of rows) if (r.updated < args[0]) rows.delete(k);
          else throw new Error("unexpected SQL " + sql);
          return {};
        },
        async first() {
          return rows.get(args[0]) ?? null;
        },
      };
      return stmt;
    },
  };
}

const KEY = "0123456789abcdef0123456789abcdef";
const db = fakeD1();
const call = async (method, key, body, env = { DB: db }) => {
  const req = new Request(`https://heatpaper.pages.dev/api/widget/${key}`, {
    method,
    body: body === undefined ? undefined : typeof body === "string" ? body : JSON.stringify(body),
  });
  const res = await onRequest({ request: req, env, params: { key } });
  const text = await res.text();
  return { status: res.status, body: text ? JSON.parse(text) : null, headers: res.headers };
};

const summary = {
  start: "2026-12-01",
  end: "2027-05-29",
  layout: "months",
  colors: { bg: 4281549141, future: 4284773515, missed: 4278190080, filler: 4282010976, label: 4291548641, ring: 4294967295,
            shades: [4279706964, 4280110808, 4282090230, 4288922109] },
  levels: { "2026-12-03": 2, "2026-12-04": 4 },
  today: { date: "2026-12-07", done: 1, total: 3 },
  tasks: ["should never be stored"],
};

let r = await call("GET", KEY);
assert.equal(r.status, 404);

r = await call("PUT", KEY, summary);
assert.equal(r.status, 200, JSON.stringify(r.body));
assert.equal(r.headers.get("access-control-allow-origin"), "*");
assert.ok(!db.rows.get(KEY).data.includes("never"), "extra fields are dropped");

r = await call("GET", KEY);
assert.equal(r.status, 200);
assert.deepEqual(r.body.levels, summary.levels);
assert.deepEqual(r.body.today, summary.today);
assert.equal(r.body.tasks, undefined);
assert.equal(typeof r.body.updated, "number");

// bad input
assert.equal((await call("GET", "not-a-key")).status, 400);
assert.equal((await call("PUT", KEY, "{oops")).status, 400);
assert.equal((await call("PUT", KEY, { ...summary, levels: { "2026-12-03": 9 } })).status, 400);
assert.equal((await call("PUT", KEY, { ...summary, start: "yesterday" })).status, 400);
assert.equal((await call("PUT", KEY, "x".repeat(70000))).status, 413);
assert.equal((await call("GET", KEY, undefined, {})).status, 503);
// a malformed "today" is dropped, the rest kept
r = await call("PUT", KEY, { ...summary, today: { date: "2026-12-07", done: 5, total: 2 } });
assert.equal(r.status, 200);
assert.equal((await call("GET", KEY)).body.today, undefined);

r = await call("DELETE", KEY);
assert.equal(r.status, 200);
assert.equal((await call("GET", KEY)).status, 404);
assert.equal((await call("OPTIONS", KEY)).status, 204);

// notes: kept short, at most 12, junk fields dropped; a bad note rejects the upload
{
  const base = { start: "2026-12-01", end: "2027-05-29", layout: "months", levels: {},
    colors: { bg: 1, future: 1, missed: 1, filler: 1, label: 1, ring: 1, shades: [1, 2, 3, 4] } };
  const many = Array.from({ length: 15 }, (_, i) => ({ t: "x".repeat(300), b: "body", r: 1700000000000 + i, secret: 1 }));
  const out = clean({ ...base, notes: many });
  assert.equal(out.notes.length, 12);
  assert.equal(out.notes[0].t.length, 120);
  assert.equal(out.notes[0].secret, undefined);
  assert.equal(clean({ ...base, notes: [{ t: 5 }] }), null);
  assert.equal(clean(base).notes, undefined);
}

console.log("widget API: all tests passed");
