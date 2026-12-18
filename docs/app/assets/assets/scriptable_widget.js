// Heatpaper widget for Scriptable - https://heatpaper.pages.dev
// Shows your Heatpaper heatmap on your iPhone's Home Screen and Lock Screen.
// Paste once: it fetches the latest widget code from Heatpaper's site every time it draws,
// so it updates itself. The key below is yours: anyone with it can see which days you were
// productive (never your tasks), so keep this script to yourself.
// For the notes widget: long-press the widget, Edit Widget, and set Parameter to: notes
const KEY = "__HEATPAPER_KEY__";
const CODE = "https://heatpaper.pages.dev/widget.js";

const fm = FileManager.local();
const saved = fm.joinPath(fm.libraryDirectory(), "heatpaper-widget-code.js");
let code = null;
try {
  const req = new Request(CODE);
  req.timeoutInterval = 10;
  const text = await req.loadString();
  if (req.response.statusCode === 200 && text.includes("Heatpaper widget code")) {
    code = text;
    fm.writeString(saved, code);
  }
} catch (e) {
  // offline: use the copy from last time
}
if (!code && fm.fileExists(saved)) code = fm.readString(saved);
if (!code) {
  const w = new ListWidget();
  w.addText("Heatpaper: connect to the internet once, then the widget appears.");
  Script.setWidget(w);
  Script.complete();
} else {
  const AsyncFunction = Object.getPrototypeOf(async function () {}).constructor;
  await new AsyncFunction("KEY", code)(KEY);
}
