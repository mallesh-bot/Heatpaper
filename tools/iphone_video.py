"""Draws the iPhone setup walkthrough for the website: docs/img/iphone.mp4 and iphone.jpg.

No iPhone needed: every screen is drawn here (iPhone-style mockups, plus real Heatpaper
screenshots from docs/img), with a tap circle and a caption per step.
Usage: python tools/iphone_video.py        (needs Pillow and ffmpeg)
shortcut: drawn mockups, not a screen recording; if iOS or Scriptable change their screens a lot, redraw.
"""
import math
import subprocess
import sys
from functools import lru_cache
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent
IMG = ROOT / "docs" / "img"
W, SH, CAP = 540, 1170, 110  # screen size, caption band below it
H = SH + CAP
FPS = 24
FADE = 0.25

FONTS = Path("C:/Windows/Fonts")


@lru_cache(None)
def F(size, weight="r"):
    name = {"r": "segoeui.ttf", "s": "seguisb.ttf", "b": "segoeuib.ttf", "m": "consola.ttf"}[weight]
    return ImageFont.truetype(str(FONTS / name), size)


BLUE = (0, 122, 255)
APP_BG = (249, 249, 255)
CARD = (219, 226, 249)
PRIMARY = (65, 95, 145)
INK = (28, 28, 30)
GREY = (142, 142, 147)
SEP = (220, 220, 225)


def wrap(text, font, width):
    lines, cur = [], ""
    for word in text.split():
        t = (cur + " " + word).strip()
        if font.getlength(t) <= width:
            cur = t
        else:
            lines.append(cur)
            cur = word
    return lines + [cur]


def text_block(d, xy, text, font, width, fill=INK, gap=6):
    x, y = xy
    for line in wrap(text, font, width):
        d.text((x, y), line, font=font, fill=fill)
        y += font.size + gap
    return y


def status(d, dark=False):
    c = (255, 255, 255) if dark else (0, 0, 0)
    d.text((48, 18), "9:41", font=F(20, "s"), fill=c)
    d.rounded_rectangle((W / 2 - 62, 12, W / 2 + 62, 48), 18, fill=(0, 0, 0))  # camera pill
    d.rounded_rectangle((W - 78, 24, W - 46, 40), 4, outline=c, width=2)
    d.rectangle((W - 75, 27, W - 55, 37), fill=c)
    for i in range(4):
        d.rectangle((W - 128 + i * 8, 38 - (i + 1) * 4, W - 123 + i * 8, 38), fill=c)


def home_bar(d, dark=False):
    c = (255, 255, 255) if dark else (0, 0, 0)
    d.rounded_rectangle((W / 2 - 70, SH - 16, W / 2 + 70, SH - 10), 3, fill=c)


def rounded(img, r):
    m = Image.new("L", img.size, 0)
    ImageDraw.Draw(m).rounded_rectangle((0, 0, img.width - 1, img.height - 1), r, fill=255)
    out = Image.new("RGBA", img.size)
    out.paste(img, (0, 0), m)
    return out


@lru_cache(None)
def app_icon(name, size=76):
    if name == "heatpaper":
        return rounded(Image.open(IMG / "icon.png").convert("RGB").resize((size, size), Image.LANCZOS), size * 0.23)
    if name == "scriptable":
        im = Image.new("RGB", (size, size), (28, 28, 30))
        d = ImageDraw.Draw(im)
        f = F(int(size * 0.42), "b")
        d.text((size / 2, size / 2), "{ }", font=f, fill=(255, 255, 255), anchor="mm")
        return rounded(im, size * 0.23)
    colors = {"Camera": (99, 99, 102), "Photos": (255, 159, 10), "Mail": (10, 132, 255), "Clock": (40, 40, 40),
              "Maps": (48, 209, 88), "Notes": (255, 214, 10), "Music": (255, 55, 95), "Settings": (142, 142, 147),
              "Weather": (100, 170, 255), "Calendar": (255, 255, 255), "Safari": (0, 122, 255), "Messages": (52, 199, 89),
              "Phone": (52, 199, 89), "App Store": (10, 132, 255), "Files": (30, 144, 255), "Wallet": (20, 20, 20)}
    im = Image.new("RGB", (size, size), colors[name])
    d = ImageDraw.Draw(im)
    d.ellipse((size * .3, size * .3, size * .7, size * .7), outline=(255, 255, 255) if name != "Calendar" else (255, 59, 48), width=4)
    return rounded(im, size * 0.23)


@lru_cache(None)
def wallpaper():
    im = Image.new("RGB", (W, SH))
    d = ImageDraw.Draw(im)
    for y in range(SH):
        k = y / SH
        d.line((0, y, W, y), fill=(int(30 + 40 * k), int(40 + 20 * k), int(90 + 40 * (1 - k))))
    return im


GRID_APPS = ["Calendar", "Photos", "Camera", "Mail", "Clock", "Maps", "Weather", "Notes", "Music", "Files", "Wallet", "Settings"]
DOCK = ["Phone", "Safari", "Messages", "Music"]


def icon_pos(i, top=110):
    col, row = i % 4, i // 4
    return 42 + col * 122, top + row * 128


def home(extra=(), jiggle=None, widget=None, dim=0):
    """Home Screen. extra: more app names after the grid. widget: an image placed top (large widget)."""
    im = wallpaper().copy()
    d = ImageDraw.Draw(im)
    top = 110
    if widget is not None:
        im.paste(widget, (34, 100), widget)
        top = 100 + widget.height + 30
    apps = ([] if widget is not None else GRID_APPS) + list(extra)
    if widget is not None:
        apps = GRID_APPS[:8 - len(extra)] + list(extra)
    for i, name in enumerate(apps):
        x, y = icon_pos(i, top)
        ic = app_icon(name.lower() if name in ("Heatpaper", "Scriptable") else name)
        if jiggle is not None:
            ic = ic.rotate(2.5 * math.sin(jiggle * 18 + i * 1.7), resample=Image.BICUBIC, expand=False)
        im.paste(ic, (x, y), ic)
        d.text((x + 38, y + 84), name, font=F(15), fill=(255, 255, 255), anchor="mt")
    # dock
    d.rounded_rectangle((18, SH - 140, W - 18, SH - 30), 36, fill=(255, 255, 255, 60) if False else (70, 80, 120))
    for i, name in enumerate(DOCK):
        ic = app_icon(name)
        im.paste(ic, (42 + i * 122, SH - 124), ic)
    status(d, dark=True)
    home_bar(d, dark=True)
    if dim:
        im = Image.blend(im, Image.new("RGB", im.size, (0, 0, 0)), dim)
    return im


def jiggle_buttons(d):
    for x0, label in ((24, "Edit"), (W - 100, "Done")):
        d.rounded_rectangle((x0, 58, x0 + 76, 94), 18, fill=(90, 95, 120))
        d.text((x0 + 38, 76), label, font=F(17, "s"), fill=(255, 255, 255), anchor="mm")


@lru_cache(None)
def app_screen(name):
    """A real Heatpaper screenshot (docs/img) without its Android status bar, with an iPhone one."""
    src = Image.open(IMG / f"phone-{name}.png").convert("RGB")  # 540 x 1200
    im = Image.new("RGB", (W, SH), APP_BG)
    im.paste(src.crop((0, 60, W, 60 + SH - 50)), (0, 50))
    d = ImageDraw.Draw(im)
    if name == "heatmap":
        # iPhone web app shows the widget card where Android shows the wallpaper card
        d.rectangle((20, 195, 520, 312), fill=APP_BG)
        d.rounded_rectangle((31, 190, 508, 300), 20, fill=CARD)
        d.rounded_rectangle((52, 230, 78, 256), 6, outline=PRIMARY, width=3)
        d.line((65, 233, 65, 253), fill=PRIMARY, width=2)
        d.line((55, 243, 75, 243), fill=PRIMARY, width=2)
        text_block(d, (96, 214), "Put your heatmap on your Home Screen as a widget. Free.", F(18), 270, fill=(40, 50, 70))
        d.rounded_rectangle((388, 225, 492, 265), 20, fill=PRIMARY)
        d.text((440, 245), "Set up", font=F(17, "s"), fill=(255, 255, 255), anchor="mm")
    d.rectangle((0, 0, W, 50), fill=APP_BG)
    status(d)
    return im


def safari(content, url="heatpaper.pages.dev"):
    im = content.copy()
    d = ImageDraw.Draw(im)
    d.rectangle((0, SH - 150, W, SH), fill=(246, 246, 248))
    d.rounded_rectangle((24, SH - 138, W - 24, SH - 88), 25, fill=(255, 255, 255), outline=SEP)
    d.text((W / 2, SH - 113), url, font=F(18), fill=INK, anchor="mm")
    y = SH - 55
    d.text((60, y), "‹", font=F(34), fill=BLUE, anchor="mm")
    d.text((160, y), "›", font=F(34), fill=(190, 190, 195), anchor="mm")
    share_icon(d, 270, y)
    d.rectangle((364, y - 12, 386, y + 12), outline=BLUE, width=2)
    d.rounded_rectangle((462, y - 12, 484, y + 12), 4, outline=BLUE, width=2)
    home_bar(d)
    return im


def share_icon(d, x, y, c=BLUE):
    d.line((x - 11, y - 4, x - 11, y + 13, x + 11, y + 13, x + 11, y - 4), fill=c, width=2)
    d.line((x, y - 16, x, y + 4), fill=c, width=2)
    d.line((x - 6, y - 10, x, y - 16, x + 6, y - 10), fill=c, width=2)


def sheet(base, top, dim=0.35):
    im = Image.blend(base, Image.new("RGB", base.size, (0, 0, 0)), dim)
    d = ImageDraw.Draw(im)
    d.rounded_rectangle((0, top, W, SH + 40), 28, fill=(242, 242, 247))
    d.rounded_rectangle((W / 2 - 22, top + 10, W / 2 + 22, top + 15), 3, fill=(200, 200, 205))
    return im, d


def group(d, top, rows, highlight=None):
    """iOS grouped list rows. rows: list of (label, right_text)."""
    h = 58
    d.rounded_rectangle((20, top, W - 20, top + h * len(rows)), 14, fill=(255, 255, 255))
    for i, (label, right) in enumerate(rows):
        y = top + i * h
        if highlight == i:
            d.rounded_rectangle((20, y, W - 20, y + h), 14, fill=(225, 230, 240))
        d.text((40, y + h / 2), label, font=F(19), fill=INK, anchor="lm")
        if right:
            d.text((W - 40, y + h / 2), right, font=F(19), fill=GREY, anchor="rm")
        if i:
            d.line((40, y, W - 20, y), fill=SEP)
    return top + h * len(rows)


# ---------------------------------------------------------------- the setup dialog

def setup_dialog(copied=False, highlight=None):
    im = Image.blend(app_screen("heatmap"), Image.new("RGB", (W, SH), (0, 0, 0)), 0.45)
    d = ImageDraw.Draw(im)
    d.rounded_rectangle((26, 120, W - 26, 1060), 28, fill=(240, 242, 250))
    d.text((56, 150), "Add a Heatpaper widget", font=F(26), fill=INK)
    y = text_block(d, (56, 200), "iPhones only allow widgets from apps, so Heatpaper uses Scriptable, a free app made for custom widgets.",
                   F(16), 420, fill=(80, 84, 96), gap=4) + 16
    steps = [
        ("Get Scriptable from the App Store (free).", "store"),
        ("Copy your widget.", "copy"),
        ("Open Scriptable, tap +, tap the empty page and choose Paste. Then tap Done. You only do this once.", None),
        ("Home Screen: touch and hold an empty spot, tap Edit → Add Widget → Scriptable, pick a size and tap Add Widget.", None),
        ("Tap the new widget, then Script → choose the script you pasted.", None),
    ]
    buttons = {}
    for n, (s, btn) in enumerate(steps, 1):
        d.ellipse((56, y, 82, y + 26), fill=CARD)
        d.text((69, y + 13), str(n), font=F(14, "s"), fill=PRIMARY, anchor="mm")
        y = text_block(d, (96, y + 1), s, F(17), 380, gap=4)
        if btn == "store":
            d.rounded_rectangle((96, y + 6, 286, y + 50), 22, outline=(120, 125, 140), width=1,
                                fill=(225, 230, 245) if highlight == "store" else None)
            d.text((191, y + 28), "Open App Store", font=F(16, "s"), fill=PRIMARY, anchor="mm")
            buttons["store"] = (191, y + 28)
            y += 56
        if btn == "copy":
            d.rounded_rectangle((96, y + 6, 266, y + 50), 22, fill=PRIMARY)
            d.text((181, y + 28), ("Copied" if copied else "Copy widget"), font=F(16, "s"), fill=(255, 255, 255), anchor="mm")
            buttons["copy"] = (181, y + 28)
            y += 56
        y += 14
    d.text((W - 66, 1020), "Done", font=F(17, "s"), fill=PRIMARY, anchor="mm")
    return im, buttons


# ---------------------------------------------------------------- scenes: (seconds, caption, draw(t), taps)

LOADER = [
    "// Heatpaper widget for Scriptable",
    "// Paste once: it updates itself.",
    'const KEY = "4f9c…e21a";',
    'const CODE = "https://heatpaper',
    '  .pages.dev/widget.js";',
    "",
    "const fm = FileManager.local();",
    "const saved = fm.joinPath(",
    "  fm.libraryDirectory(),",
    '  "heatpaper-widget-code.js");',
    "let code = null;",
    "try {",
    "  const req = new Request(CODE);",
    "  …",
]


@lru_cache(None)
def heatmap_widget(size=(472, 290), empty=False):
    im = Image.new("RGB", size, (51, 65, 85) if not empty else (60, 60, 67))
    if empty:
        d = ImageDraw.Draw(im)
        text_block(d, (40, size[1] / 2 - 30), "Select script in widget configurator", F(20), size[0] - 80, fill=(200, 200, 205))
    else:
        src = Image.open(IMG / "phone-heatmap.png").convert("RGB").crop((60, 455, 480, 660))
        src = src.resize((size[0] - 40, int((size[0] - 40) * src.height / src.width)), Image.LANCZOS)
        im.paste(src, (20, (size[1] - src.height) // 2))
    return rounded(im, 40)


def s_safari(t):
    return safari(app_screen("today"))


def s_share(t):
    im, d = sheet(safari(app_screen("today")), 470)
    ic = app_icon("heatpaper", 56)
    im.paste(ic, (32, 500), ic)
    d.text((104, 504), "Heatpaper", font=F(19, "s"), fill=INK)
    d.text((104, 532), "heatpaper.pages.dev", font=F(15), fill=GREY)
    for i, n in enumerate(["Messages", "Mail", "Notes", "Files"]):
        ic = app_icon(n, 64)
        im.paste(ic, (40 + i * 124, 590), ic)
        d.text((72 + i * 124, 662), n, font=F(14), fill=INK, anchor="mt")
    group(d, 710, [("Copy", ""), ("Add to Reading List", ""), ("Add Bookmark", ""), ("Add to Home Screen", "+")],
          highlight=3 if t > 2.0 else None)
    return im


def s_add(t):
    im, d = sheet(safari(app_screen("today")), 70, dim=0.4)
    d.text((40, 110), "Cancel", font=F(19), fill=BLUE)
    d.text((W / 2, 122), "Add to Home Screen", font=F(19, "s"), fill=INK, anchor="mm")
    d.text((W - 40, 122), "Add", font=F(19, "s"), fill=BLUE, anchor="rm")
    d.rounded_rectangle((20, 170, W - 20, 290), 14, fill=(255, 255, 255))
    ic = app_icon("heatpaper", 76)
    im.paste(ic, (36, 192), ic)
    d.text((132, 205), "Heatpaper", font=F(19), fill=INK)
    d.line((132, 238, W - 40, 238), fill=SEP)
    d.text((132, 248), "https://heatpaper.pages.dev/app/", font=F(15), fill=GREY)
    return im


def s_home_new(t):
    k = min(1, t / 0.5)
    im = home(extra=[])
    ic = app_icon("heatpaper")
    size = max(1, int(76 * (0.4 + 0.6 * k)))
    ic2 = ic.resize((size, size), Image.LANCZOS)
    x, y = icon_pos(12)
    im.paste(ic2, (x + (76 - size) // 2, y + (76 - size) // 2), ic2)
    if k == 1:
        ImageDraw.Draw(im).text((x + 38, y + 84), "Heatpaper", font=F(15), fill=(255, 255, 255), anchor="mt")
    return im


def s_heatmap(t):
    return app_screen("heatmap")


def s_dialog_store(t):
    return setup_dialog(highlight="store" if t > 1.6 else None)[0]


def s_store(t):
    im = Image.new("RGB", (W, SH), (255, 255, 255))
    d = ImageDraw.Draw(im)
    status(d)
    d.text((24, 64), "‹ Heatpaper", font=F(18), fill=BLUE)
    ic = app_icon("scriptable", 140)
    im.paste(ic, (28, 120), ic)
    d.text((190, 130), "Scriptable", font=F(28, "s"), fill=INK)
    d.text((190, 172), "Automate iOS", font=F(18), fill=GREY)
    if t < 1.6:
        btn, label = (190, 214, 280, 250), "Get"
    elif t < 2.4:
        btn, label = None, None
        a = (t - 1.6) / 0.8 * 360
        d.arc((215, 212, 255, 252), -90, -90 + a, fill=BLUE, width=3)
    else:
        btn, label = (190, 214, 290, 250), "Open"
    if btn:
        d.rounded_rectangle(btn, 18, fill=BLUE)
        d.text(((btn[0] + btn[2]) / 2, 232), label, font=F(17, "b"), fill=(255, 255, 255), anchor="mm")
    d.line((24, 300, W - 24, 300), fill=SEP)
    d.text((24, 320), "Free  ·  Ages 4+  ·  Developer Tools", font=F(16), fill=GREY)
    for i in range(3):
        d.rounded_rectangle((24 + i * 172, 370, 180 + i * 172, 700), 18, fill=(240, 240, 245))
    home_bar(d)
    return im


def s_dialog_copy(t):
    return setup_dialog(copied=t > 1.3)[0]


def s_scripts(t):
    im = Image.new("RGB", (W, SH), (242, 242, 247))
    d = ImageDraw.Draw(im)
    status(d)
    d.text((W - 44, 88), "+", font=F(40), fill=BLUE, anchor="mm")
    d.text((24, 120), "Scripts", font=F(36, "b"), fill=INK)
    d.rounded_rectangle((24, 180, W - 24, 222), 12, fill=(228, 228, 234))
    d.text((48, 201), "Search", font=F(18), fill=GREY, anchor="lm")
    d.text((W / 2, 560), "No scripts yet", font=F(20), fill=GREY, anchor="mm")
    home_bar(d)
    return im


def s_editor(t):
    im = Image.new("RGB", (W, SH), (255, 255, 255))
    d = ImageDraw.Draw(im)
    status(d)
    d.text((28, 82), "Done", font=F(19, "s"), fill=BLUE)
    d.text((W / 2, 94), "Untitled Script", font=F(19, "s"), fill=INK, anchor="mm")
    d.line((0, 126, W, 126), fill=SEP)
    pasted = t > 2.3
    if 1.2 < t <= 2.3:
        d.rounded_rectangle((200, 200, 300, 246), 10, fill=(44, 44, 46))
        d.polygon(((242, 246), (258, 246), (250, 256)), fill=(44, 44, 46))
        d.text((250, 223), "Paste", font=F(17), fill=(255, 255, 255), anchor="mm")
    if pasted:
        for i, line in enumerate(LOADER):
            d.text((14, 146 + i * 28), str(i + 1).rjust(2), font=F(15, "m"), fill=(190, 190, 195))
            d.text((50, 146 + i * 28), line, font=F(15, "m"), fill=(30, 110, 60) if line.startswith("//") else INK)
    d.rectangle((0, SH - 90, W, SH), fill=(246, 246, 248))
    d.polygon(((W - 60, SH - 70), (W - 60, SH - 42), (W - 36, SH - 56)), fill=BLUE)  # run
    home_bar(d)
    return im


def s_jiggle_edit(t):
    im = home(extra=["Heatpaper", "Scriptable"], jiggle=t)
    d = ImageDraw.Draw(im)
    jiggle_buttons(d)
    if t > 1.5:
        d.rounded_rectangle((24, 104, 254, 220), 16, fill=(245, 245, 248))
        d.text((44, 135), "Add Widget", font=F(19), fill=INK, anchor="lm")
        d.line((24, 162, 254, 162), fill=SEP)
        d.text((44, 191), "Edit Pages", font=F(19), fill=INK, anchor="lm")
    return im


def s_gallery(t):
    base = home(extra=["Heatpaper", "Scriptable"], jiggle=0).filter(ImageFilter.GaussianBlur(8))
    im, d = sheet(base, 70, dim=0.3)
    if t < 2.2:
        d.rounded_rectangle((24, 110, W - 24, 154), 12, fill=(228, 228, 234))
        typed = "Scriptable"[: max(0, int((t - 0.3) / 0.08))] if t > 0.3 else ""
        d.text((52, 132), typed or "Search Widgets", font=F(18), fill=INK if typed else GREY, anchor="lm")
        if typed == "Scriptable":
            ic = app_icon("scriptable", 50)
            im.paste(ic, (30, 186), ic)
            d.text((96, 211), "Scriptable", font=F(20), fill=INK, anchor="lm")
            d.line((96, 246, W - 24, 246), fill=SEP)
    else:
        d.text((W - 40, 112), "×", font=F(22), fill=GREY, anchor="mm")
        ic = app_icon("scriptable", 40)
        im.paste(ic, (W // 2 - 76, 140), ic)
        d.text((W / 2 + 26, 160), "Scriptable", font=F(22, "s"), fill=INK, anchor="mm")
        d.text((W / 2, 210), "Run scripts as widgets.", font=F(17), fill=GREY, anchor="mm")
        w = heatmap_widget((420, 300), empty=True)
        im.paste(w, (60, 290), w)
        for i in range(3):
            d.ellipse((W / 2 - 26 + i * 20, 630, W / 2 - 18 + i * 20, 638), fill=INK if i == 2 else (190, 190, 195))
        d.rounded_rectangle((120, 900, W - 120, 956), 28, fill=BLUE)
        d.text((W / 2, 928), "+  Add Widget", font=F(19, "s"), fill=(255, 255, 255), anchor="mm")
    return im


def s_pick(t):
    im = home(extra=["Heatpaper", "Scriptable"][:0], jiggle=t, widget=heatmap_widget(empty=True))
    d = ImageDraw.Draw(im)
    jiggle_buttons(d)
    if t > 1.0:
        im, d = sheet(im, 640 if t <= 2.6 else 640, dim=0.25)
        if t <= 2.6 or t > 3.9:
            chosen = t > 3.9
            group(d, 690, [("Script", ("Untitled Script" if chosen else "Choose") + "  ›"),
                           ("When Interacting", "Open App  ›"), ("Parameter", "Text")])
        else:
            d.text((40, 690), "‹ Back", font=F(19), fill=BLUE)
            group(d, 740, [("Untitled Script", "")], highlight=0 if t > 3.4 else None)
    return im


def s_done(t):
    im = home(extra=["Heatpaper", "Scriptable"], widget=heatmap_widget())
    return im


SCENES = [
    (3.6, "1. Open heatpaper.pages.dev/app in Safari, tap Share", s_safari, [(2.4, 270, SH - 55)]),
    (3.4, "2. Tap Add to Home Screen", s_share, [(2.0, 200, 913)]),
    (2.6, "Then tap Add", s_add, [(1.6, W - 60, 122)]),
    (3.0, "Heatpaper is on your Home Screen. Open it", s_home_new, [(2.0, icon_pos(12)[0] + 38, icon_pos(12)[1] + 38)]),
    (3.4, "3. Heatmap tab → Set up", s_heatmap, [(2.2, 440, 245)]),
    (3.0, "4. Get Scriptable, a free app", s_dialog_store, [(1.6, 191, 0)]),  # y filled in below
    (3.6, "Tap Get (it's free)", s_store, [(1.5, 235, 232), (3.0, 240, 232)]),
    (3.0, "5. Back in Heatpaper, tap Copy widget", s_dialog_copy, [(1.3, 181, 0)]),
    (2.6, "6. In Scriptable, tap +", s_scripts, [(1.6, W - 44, 88)]),
    (5.0, "Tap the empty page → Paste → Done. Only once!", s_editor, [(0.9, 250, 300), (2.2, 250, 223), (4.0, 50, 94)]),
    (3.6, "7. Hold an empty spot on the Home Screen, tap Edit", s_jiggle_edit, [(1.2, 62, 76), (2.7, 120, 135)]),
    (4.6, "Search Scriptable, then Add Widget", s_gallery, [(1.6, 200, 211), (3.6, W / 2, 928)]),
    (5.2, "8. Tap the widget → Script → pick your script", s_pick, [(0.8, 270, 250), (2.0, 270, 719), (3.4, 200, 769)]),
    (4.5, "Done! It updates by itself", s_done, []),
]
_, btns = setup_dialog()
SCENES[5] = (*SCENES[5][:3], [(1.6, *btns["store"])])
SCENES[7] = (*SCENES[7][:3], [(1.3, *btns["copy"])])


def tap_overlay(im, t, taps):
    for tt, x, y in taps:
        k = (t - tt + 0.35) / 0.7  # 0..1 around the tap
        if 0 <= k <= 1:
            r = 30 - 8 * math.sin(k * math.pi)
            a = int(150 * math.sin(k * math.pi))
            layer = Image.new("RGBA", im.size)
            ImageDraw.Draw(layer).ellipse((x - r, y - r, x + r, y + r), fill=(255, 255, 255, a), outline=(80, 80, 90, a), width=3)
            im = Image.alpha_composite(im.convert("RGBA"), layer).convert("RGB")
    return im


def caption(text, step_fade=1.0):
    band = Image.new("RGB", (W, CAP), (13, 17, 23))
    d = ImageDraw.Draw(band)
    lines = wrap(text, F(23, "s"), W - 48)
    y0 = CAP / 2 - (len(lines) * 30) / 2
    for i, line in enumerate(lines):
        d.text((W / 2, y0 + i * 30 + 15), line, font=F(23, "s"), fill=(240, 246, 252), anchor="mm")
    return band


def frame(i):
    t = i / FPS
    for n, (dur, cap, draw, taps) in enumerate(SCENES):
        if t < dur or n == len(SCENES) - 1:
            break
        t -= dur
    im = tap_overlay(draw(t), t, taps)
    if t < FADE and n:
        pdur, _, pdraw, _ = SCENES[n - 1]
        im = Image.blend(pdraw(pdur - 0.01), im, t / FADE)
    out = Image.new("RGB", (W, H))
    out.paste(im, (0, 0))
    out.paste(caption(cap), (0, SH))
    return out


def main():
    total = sum(s[0] for s in SCENES)
    frames = int(total * FPS)
    out = IMG / "iphone.mp4"
    ff = subprocess.Popen(["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{W}x{H}",
                           "-r", str(FPS), "-i", "-", "-c:v", "libx264", "-preset", "slow", "-crf", "28",
                           "-pix_fmt", "yuv420p", "-movflags", "+faststart", str(out)], stdin=subprocess.PIPE)
    for i in range(frames):
        ff.stdin.write(frame(i).tobytes())
    ff.stdin.close()
    if ff.wait():
        sys.exit("ffmpeg failed")
    frame(frames - 1).save(IMG / "iphone.jpg", quality=80)
    print(f"{out} {total:.1f}s {out.stat().st_size // 1024} KB")


if __name__ == "__main__":
    if len(sys.argv) > 1 and sys.argv[1] == "--stills":  # one picture per step, for checking
        t0 = 0
        for n, s in enumerate(SCENES):
            frame(int((t0 + s[0] - 0.4) * FPS)).save(Path(sys.argv[2]) / f"step{n:02d}.png")
            t0 += s[0]
    else:
        main()
