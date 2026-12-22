// Heatpaper widget code for Scriptable - https://heatpaper.pages.dev
// The small script people paste into Scriptable (assets/scriptable_widget.js) downloads this
// file each time the widget draws, so fixes reach every iPhone without pasting again.
// It runs with KEY (the person's private widget key) passed in.
const API = "https://heatpaper.pages.dev/api/widget/" + KEY;
const APP = "https://heatpaper.pages.dev/app/";
const VERSION = 1;

// ---------------------------------------------------------------- days

const pad2 = (n) => String(n).padStart(2, "0");
const dayKey = (d) => `${d.getFullYear()}-${pad2(d.getMonth() + 1)}-${pad2(d.getDate())}`;
const parseDay = (s) => {
  const [y, m, d] = s.split("-").map(Number);
  return new Date(y, m - 1, d);
};
const addDays = (d, n) => new Date(d.getFullYear(), d.getMonth(), d.getDate() + n);
const daysBetween = (a, b) =>
  Math.round((Date.UTC(b.getFullYear(), b.getMonth(), b.getDate()) - Date.UTC(a.getFullYear(), a.getMonth(), a.getDate())) / 86400000);
const sameDay = (a, b) => dayKey(a) === dayKey(b);
const mondayIndex = (d) => (d.getDay() + 6) % 7; // 0 = Monday
const sundayIndex = (d) => d.getDay(); // 0 = Sunday
const firstOfMonth = (d) => new Date(d.getFullYear(), d.getMonth(), 1);
const daysInMonth = (d) => new Date(d.getFullYear(), d.getMonth() + 1, 0).getDate();
const MONTHS = ["JANUARY", "FEBRUARY", "MARCH", "APRIL", "MAY", "JUNE", "JULY", "AUGUST", "SEPTEMBER", "OCTOBER", "NOVEMBER", "DECEMBER"];

// ---------------------------------------------------------------- data

/** The summary the Heatpaper app uploaded, or the last one seen when offline. */
async function loadSummary() {
  const fm = FileManager.local();
  const cache = fm.joinPath(fm.libraryDirectory(), "heatpaper-widget-" + KEY.slice(0, 8) + ".json");
  try {
    const req = new Request(API);
    req.timeoutInterval = 15;
    const data = await req.loadJSON();
    const status = req.response && req.response.statusCode;
    if (status === 200 && data && data.start) {
      fm.writeString(cache, JSON.stringify(data));
      return { data };
    }
    if (status === 404) return { message: "Open Heatpaper to fill this in." };
  } catch (e) {
    // offline: fall back to the last copy
  }
  if (fm.fileExists(cache)) return { data: JSON.parse(fm.readString(cache)) };
  return { message: "Can't reach Heatpaper right now." };
}

function argb(v) {
  return new Color("#" + (v & 0xffffff).toString(16).padStart(6, "0"), ((v >>> 24) & 0xff) / 255);
}

/** The theme's second shade as a solid block, darkened until white text on it is easy to read. */
function blockOf(v) {
  let rgb = [16, 8, 0].map((b) => (v >>> b) & 0xff);
  const lum = () => rgb.map((x) => x / 255).map((x) => (x <= 0.04045 ? x / 12.92 : ((x + 0.055) / 1.055) ** 2.4))
    .reduce((t, x, i) => t + x * [0.2126, 0.7152, 0.0722][i], 0);
  while (1.05 / (lum() + 0.05) < 4.5) rgb = rgb.map((x) => x * 0.96);
  return new Color("#" + rgb.map((x) => Math.floor(x).toString(16).padStart(2, "0")).join(""));
}

const ARCTIC = {
  block: blockOf(0xff1d4ed8),
  bg: argb(0xff334155), future: argb(0xff64748b), missed: argb(0xff000000), filler: argb(0xff3a4960),
  label: argb(0xffcbd5e1), ring: argb(0xffffffff),
  shades: [argb(0xff172554), argb(0xff1d4ed8), argb(0xff3b82f6), argb(0xff93c5fd)],
};

// Lock Screen widgets are tinted by iOS, so they use brightness steps instead of colours.
const LOCK = {
  bg: new Color("#000000", 0), future: new Color("#ffffff", 0.22), missed: new Color("#ffffff", 0.08),
  filler: new Color("#000000", 0), label: new Color("#ffffff"), ring: new Color("#ffffff"),
  shades: [0.45, 0.62, 0.8, 1].map((a) => new Color("#ffffff", a)),
};

function heatmap(s, today) {
  const c = s.colors;
  const colors = c
    ? { block: blockOf(c.shades[1]), bg: argb(c.bg), future: argb(c.future), missed: argb(c.missed), filler: argb(c.filler), label: argb(c.label), ring: argb(c.ring), shades: c.shades.map(argb) }
    : ARCTIC;
  const start = parseDay(s.start);
  const end = parseDay(s.end);
  const levels = s.levels || {};
  const level = (d) => levels[dayKey(d)] || 0;
  const inRange = (d) => d >= start && d <= end;
  let streak = 0;
  for (let d = level(today) > 0 ? today : addDays(today, -1); inRange(d) && level(d) > 0; d = addDays(d, -1)) streak++;
  const total = daysBetween(start, end) + 1;
  const counts = s.today && s.today.date === dayKey(today) ? s.today : null;
  return {
    start, end, grid: s.layout === "grid", level, inRange, streak, total, counts, colors,
    dayNumber: Math.min(Math.max(daysBetween(start, today) + 1, 0), total),
  };
}

// ---------------------------------------------------------------- drawing

/** Draws heatmap squares like the app and the wallpapers, sized to any rectangle. */
function painter(dc, m, colors, today) {
  const color = (d) => {
    if (!m.inRange(d)) return colors.filler;
    const l = m.level(d);
    if (l > 0) return colors.shades[Math.min(l, 4) - 1];
    return d < today ? colors.missed : colors.future;
  };

  function cell(x, y, pitch, d) {
    const size = pitch * 0.8;
    const r = pitch * 0.18;
    const p = new Path();
    p.addRoundedRect(new Rect(x, y, size, size), r, r);
    dc.addPath(p);
    dc.setFillColor(color(d));
    dc.fillPath();
    if (sameDay(d, today) && m.inRange(d)) {
      const pad = size * 0.17;
      const q = new Path();
      q.addRoundedRect(new Rect(x - pad, y - pad, size + 2 * pad, size + 2 * pad), r + pad, r + pad);
      dc.addPath(q);
      dc.setStrokeColor(colors.ring);
      dc.setLineWidth(Math.max(1, size * 0.08));
      dc.strokePath();
    }
  }

  /** Weeks as columns, Sunday on top, wrapped into as many bands as gives the biggest squares. */
  function weeks(r, from, to, maxBands = 8) {
    const first = addDays(from, -sundayIndex(from));
    const count = Math.max(1, Math.floor(daysBetween(first, to) / 7) + 1);
    const gap = 0.8;
    let best = { pitch: 0, bands: 1, per: count };
    for (let b = 1; b <= Math.min(maxBands, count); b++) {
      const per = Math.ceil(count / b);
      const pitch = Math.min(r.width / per, r.height / (b * 7 + (b - 1) * gap));
      if (pitch > best.pitch) best = { pitch, bands: b, per };
    }
    const { pitch, bands, per } = best;
    const off = pitch * 0.1;
    const gx = r.x + (r.width - Math.min(per, count) * pitch) / 2 + off;
    const gy = r.y + (r.height - (bands * 7 + (bands - 1) * gap) * pitch) / 2 + off;
    for (let wk = 0; wk < count; wk++) {
      const band = Math.floor(wk / per);
      const col = wk % per;
      for (let wd = 0; wd < 7; wd++) {
        cell(gx + col * pitch, gy + (band * (7 + gap) + wd) * pitch, pitch, addDays(first, wk * 7 + wd));
      }
    }
  }

  /** As many weeks as fit across at full height, keeping today in view. */
  function recentWeeks(r) {
    const pitch = r.height / 7;
    const cols = Math.max(1, Math.floor(r.width / pitch));
    const first = addDays(m.start, -sundayIndex(m.start));
    const total = Math.floor(daysBetween(first, m.end) / 7) + 1;
    if (total <= cols) return weeks(r, m.start, m.end, 1);
    const todayWeek = Math.floor(daysBetween(first, today) / 7);
    const startWeek = Math.max(0, Math.min(todayWeek - Math.floor((cols * 2) / 3), total - cols));
    const from = addDays(first, startWeek * 7);
    weeks(r, from, addDays(from, cols * 7 - 1), 1);
  }

  /** One small calendar per month of the goal, Monday first, arranged for the biggest squares. */
  function months(r) {
    const list = [];
    for (let mo = firstOfMonth(m.start); mo <= m.end; mo = new Date(mo.getFullYear(), mo.getMonth() + 1, 1)) {
      const lead = mondayIndex(mo);
      const days = [];
      for (let i = 0; i < daysInMonth(mo); i++) {
        const d = addDays(mo, i);
        if (m.inRange(d)) days.push(d);
      }
      if (!days.length) continue;
      const rows = days.map((d) => Math.floor((d.getDate() - 1 + lead) / 7));
      const lo = Math.min(...rows);
      list.push({ first: mo, days, lead, rowMin: lo, rows: Math.max(...rows) - lo + 1 });
    }
    if (!list.length) return;
    const labelU = 1.5, gapU = 0.8, colGapU = 1.5;
    const groups = (n) => {
      const g = [];
      for (let i = 0; i < list.length; i += n) g.push(list.slice(i, i + n));
      return g;
    };
    const unitsH = (g) => g.reduce((t, row) => t + Math.max(...row.map((x) => x.rows)), 0) + g.length * labelU + (g.length - 1) * gapU;
    let perRow = 1, pitch = 0;
    for (let n = 1; n <= Math.min(6, list.length); n++) {
      const p = Math.min(r.width / (n * 7 + (n - 1) * colGapU), r.height / unitsH(groups(n)));
      if (p > pitch) {
        pitch = p;
        perRow = n;
      }
    }
    const rowsOfMonths = groups(perRow);
    const fontSize = Math.max(pitch * 0.62, 6);
    dc.setFont(Font.boldSystemFont(fontSize));
    dc.setTextColor(colors.label);
    dc.setTextAlignedLeft();
    let top = r.y + (r.height - unitsH(rowsOfMonths) * pitch) / 2;
    for (const row of rowsOfMonths) {
      const rh = Math.max(...row.map((x) => x.rows));
      const rowW = (row.length * 7 + (row.length - 1) * colGapU) * pitch;
      const left = r.x + (r.width - rowW) / 2 + pitch * 0.1;
      row.forEach((mo, i) => {
        const x0 = left + i * (7 + colGapU) * pitch;
        const full = MONTHS[mo.first.getMonth()];
        const name = full.length * fontSize * 0.72 <= 7 * pitch ? full : full.slice(0, 3);
        dc.drawTextInRect(name, new Rect(x0, top + labelU * pitch - pitch * 0.3 - fontSize * 1.25, 7 * pitch + 20, fontSize * 1.4));
        for (const d of mo.days) {
          const rowIdx = Math.floor((d.getDate() - 1 + mo.lead) / 7) - mo.rowMin;
          cell(x0 + mondayIndex(d) * pitch, top + labelU * pitch + rowIdx * pitch, pitch, d);
        }
      });
      top += (labelU + rh + gapU) * pitch;
    }
  }

  /** The whole month holding `day`, Monday first. */
  function month(r, day) {
    const mo = firstOfMonth(day);
    const lead = mondayIndex(mo);
    const count = daysInMonth(mo);
    const rows = Math.floor((count - 1 + lead) / 7) + 1;
    const pitch = Math.min(r.width / 7, r.height / rows);
    const x0 = r.x + (r.width - 7 * pitch) / 2 + pitch * 0.1;
    const y0 = r.y + (r.height - rows * pitch) / 2 + pitch * 0.1;
    for (let i = 0; i < count; i++) {
      const d = addDays(mo, i);
      cell(x0 + mondayIndex(d) * pitch, y0 + Math.floor((i + lead) / 7) * pitch, pitch, d);
    }
  }

  return { weeks, recentWeeks, months, month };
}

function text(dc, s, rect, { size = 13, weight = "semibold", color, align = "left" } = {}) {
  dc.setFont(weight === "bold" ? Font.boldSystemFont(size) : weight === "regular" ? Font.systemFont(size) : Font.semiboldSystemFont(size));
  dc.setTextColor(color);
  if (align === "right") dc.setTextAlignedRight();
  else if (align === "center") dc.setTextAlignedCenter();
  else dc.setTextAlignedLeft();
  dc.drawTextInRect(s, rect);
}

// Widget sizes in points (iPhone 15/16); iOS scales the picture to the exact size.
const SIZES = {
  small: [170, 170], medium: [364, 170], large: [364, 382], extraLarge: [364, 382],
  accessoryRectangular: [172, 76], accessoryCircular: [76, 76],
};

function canvas(family) {
  const [w, h] = SIZES[family] || SIZES.large;
  const dc = new DrawContext();
  dc.size = new Size(w, h);
  dc.opaque = false;
  dc.respectScreenScale = true;
  return { dc, w, h };
}

function drawHome(family, m, today) {
  const { dc, w, h } = canvas(family);
  const c = m.colors;
  dc.setFillColor(c.bg);
  dc.fillRect(new Rect(0, 0, w, h));
  const p = painter(dc, m, c, today);
  const P = 16;
  const counts = m.counts;
  const left = counts ? counts.total - counts.done : 0;
  const title = !counts || counts.total === 0 ? "No tasks yet" : left === 0 ? "All done" : `${left} left`;
  const progress = m.streak > 0
    ? `${m.streak} day streak`
    : today < m.start ? `Starts in ${daysBetween(today, m.start)} days`
    : today > m.end ? "Goal finished"
    : `Day ${m.dayNumber} of ${m.total}`;

  // Colour block with what's left today, heatmap below.
  const small = family === "small";
  const head = small ? 44 : family === "medium" ? 48 : 60;
  const size = small ? 19 : family === "medium" ? 24 : 30;
  const white = new Color("#ffffff");
  dc.setFillColor(c.block);
  dc.fillRect(new Rect(0, 0, w, head));
  text(dc, title, new Rect(P, (head - size * 1.2) / 2, w * 0.6, size * 1.3), { size, color: white });
  if (!small) text(dc, progress, new Rect(w * 0.5, (head - 17) / 2, w * 0.5 - P, 18), { size: 14, color: white, align: "right" });

  const area = new Rect(P, head + 12, w - 2 * P, h - head - 26);
  if (small) p.month(area, today);
  else if (family === "medium") p.recentWeeks(area);
  else if (m.grid) p.weeks(area, m.start, m.end);
  else p.months(area);
  return dc.getImage();
}

function drawLock(family, m, today) {
  const { dc, w, h } = canvas(family);
  const white = new Color("#ffffff");
  const counts = m.counts;
  const short = counts && counts.total > 0 ? `${counts.done}/${counts.total}` : null;
  if (family === "accessoryCircular") {
    const cx = w / 2, cy = h / 2, rad = w / 2 - 5;
    const ring = (from, to, color) => {
      const pts = [];
      for (let i = 0; i <= 60; i++) {
        const a = -Math.PI / 2 + (from + (to - from) * (i / 60)) * 2 * Math.PI;
        pts.push(new Point(cx + rad * Math.cos(a), cy + rad * Math.sin(a)));
      }
      const path = new Path();
      path.addLines(pts);
      dc.addPath(path);
      dc.setStrokeColor(color);
      dc.setLineWidth(5);
      dc.strokePath();
    };
    ring(0, 1, new Color("#ffffff", 0.25));
    const frac = counts && counts.total > 0 ? counts.done / counts.total : 0;
    if (frac > 0) ring(0, frac, white);
    text(dc, short || "-", new Rect(0, cy - 15, w, 20), { size: 16, weight: "bold", color: white, align: "center" });
    text(dc, "today", new Rect(0, cy + 5, w, 12), { size: 9, color: white, align: "center" });
  } else {
    text(dc, short ? `${short} today` : "Heatpaper", new Rect(0, 1, w * 0.7, 17), { size: 13, color: white });
    if (m.streak > 0) text(dc, `${m.streak} days`, new Rect(w * 0.5, 1, w * 0.5, 17), { size: 13, color: white, align: "right" });
    painter(dc, m, LOCK, today).recentWeeks(new Rect(0, 20, w, h - 20));
  }
  return dc.getImage();
}

function drawMessage(family, message) {
  const { dc, w, h } = canvas(family);
  const lock = family.startsWith("accessory");
  if (!lock) {
    dc.setFillColor(ARCTIC.bg);
    dc.fillRect(new Rect(0, 0, w, h));
  }
  const color = lock ? new Color("#ffffff") : ARCTIC.label;
  if (family === "accessoryCircular") {
    text(dc, "-", new Rect(0, h / 2 - 12, w, 22), { size: 18, weight: "bold", color, align: "center" });
  } else if (lock) {
    text(dc, "Heatpaper", new Rect(0, 2, w, 18), { size: 13, color });
    text(dc, message, new Rect(0, 22, w, 50), { size: 11, weight: "regular", color });
  } else {
    text(dc, "Heatpaper", new Rect(12, h / 2 - 26, w - 24, 18), { size: 14, weight: "bold", color, align: "center" });
    text(dc, message, new Rect(12, h / 2 - 4, w - 24, 40), { size: 11, weight: "regular", color, align: "center" });
  }
  return dc.getImage();
}

// ---------------------------------------------------------------- notes widget

function fmtReminder(ms) {
  const d = new Date(ms);
  const df = new DateFormatter();
  df.useShortTimeStyle();
  df.dateFormat = sameDay(d, new Date()) ? "'Today' h:mm a" : "MMM d, h:mm a";
  return df.string(d);
}

/** Native text rows: the newest notes with their reminders. */
function fillNotes(w, family, data) {
  const lock = family.startsWith("accessory");
  const c = data && data.colors ? { block: blockOf(data.colors.shades[1]), bg: argb(data.colors.bg), label: argb(data.colors.label), accent: argb(data.colors.shades[3]) }
    : { block: ARCTIC.block, bg: ARCTIC.bg, label: ARCTIC.label, accent: ARCTIC.shades[3] };
  const fg = lock ? new Color("#ffffff") : c.label;
  let body = w;
  if (lock) {
    const head = w.addText("Notes");
    head.font = Font.boldSystemFont(13);
    head.textColor = fg;
    w.addSpacer(2);
  } else {
    w.backgroundColor = c.bg;
    w.setPadding(0, 0, 0, 0);
    const top = w.addStack();
    top.backgroundColor = c.block;
    top.setPadding(10, 16, 9, 16);
    const head = top.addText("Notes");
    head.font = Font.semiboldSystemFont(family === "large" ? 28 : 20);
    head.textColor = new Color("#ffffff");
    top.addSpacer();
    body = w.addStack();
    body.layoutVertically();
    body.setPadding(10, 16, 0, 16);
  }
  const notes = data && data.notes;
  if (!notes) {
    const t = body.addText(data ? "In Heatpaper: Settings → iPhone widget → Show notes." : "Open Heatpaper to fill this in.");
    t.font = Font.systemFont(12);
    t.textColor = fg;
    w.addSpacer();
    return;
  }
  if (notes.length === 0) {
    const t = body.addText("No notes yet.");
    t.font = Font.systemFont(13);
    t.textColor = fg;
    w.addSpacer();
    return;
  }
  const max = { small: 3, medium: 3, large: 9, accessoryRectangular: 2 }[family] || 3;
  for (const n of notes.slice(0, max)) {
    const row = body.addStack();
    row.layoutHorizontally();
    row.centerAlignContent();
    const t = row.addText(n.t);
    t.font = Font.semiboldSystemFont(lock ? 12 : 14);
    t.textColor = fg;
    t.lineLimit = 1;
    if (n.r && family !== "small" && !lock) {
      row.addSpacer(6);
      const r = row.addText(fmtReminder(n.r));
      r.font = Font.systemFont(11);
      r.textColor = c.accent;
      r.lineLimit = 1;
    }
    if (n.b && family === "large") {
      const b = body.addText(n.b);
      b.font = Font.systemFont(12);
      b.textColor = fg;
      b.textOpacity = 0.7;
      b.lineLimit = 1;
    }
    body.addSpacer(lock ? 1 : 5);
  }
  w.addSpacer();
}

// ---------------------------------------------------------------- widget

async function main() {
  const family = config.widgetFamily || "large"; // run in the app: show the large size
  const { data, message } = await loadSummary();
  const now = new Date();
  const today = new Date(now.getFullYear(), now.getMonth(), now.getDate());
  const w = new ListWidget();
  w.url = APP;
  // Draw again in a few minutes (iOS decides exactly when) and just after midnight.
  const midnight = new Date(today.getFullYear(), today.getMonth(), today.getDate() + 1, 0, 0, 30);
  w.refreshAfterDate = new Date(Math.min(now.getTime() + 15 * 60 * 1000, midnight.getTime()));

  if (/note/i.test(args.widgetParameter || "")) {
    w.url = APP + "?tab=notes";
    if (family === "accessoryInline") {
      const n = data && data.notes && data.notes[0];
      w.addText(n ? n.t : "Heatpaper notes");
    } else {
      fillNotes(w, family, data);
    }
  } else if (family === "accessoryInline") {
    const m = data && heatmap(data, today);
    const c = m && m.counts;
    const short = c && c.total > 0 ? `${c.done}/${c.total} today` : "no tasks yet";
    w.addText(m ? (m.streak > 0 ? `${m.streak} day streak · ${short}` : `Heatpaper · ${short}`) : "Heatpaper");
  } else {
    const lock = family.startsWith("accessory");
    const m = data && heatmap(data, today);
    const image = !m ? drawMessage(family, message || "")
      : lock ? drawLock(family, m, today)
      : drawHome(family, m, today);
    w.setPadding(0, 0, 0, 0);
    if (!lock) w.backgroundColor = m ? m.colors.bg : ARCTIC.bg;
    const img = w.addImage(image);
    if (lock || !m) img.applyFittingContentMode();
    else img.applyFillingContentMode(); // the colour block reaches the edges on every iPhone
    img.centerAlignImage();
  }

  if (config.runsInWidget) {
    Script.setWidget(w);
  } else {
    await w.presentLarge();
  }
  Script.complete();
}

await main();
