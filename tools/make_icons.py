"""Draws the Heatpaper icon (a 3x3 heatmap) and writes Android, Windows and tray sizes.
   python tools/make_icons.py
"""
import json
from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
BG = (17, 24, 39)
CELLS = [  # arctic shades, darker = less done
    (29, 78, 216), (147, 197, 253), (59, 130, 246),
    (23, 37, 84), (59, 130, 246), (147, 197, 253),
    (147, 197, 253), (29, 78, 216), (59, 130, 246),
]


def draw(size, full_bleed=False):
    s = size * 4  # supersample
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    if full_bleed:
        d.rectangle([0, 0, s, s], fill=BG)
    else:
        d.rounded_rectangle([0, 0, s - 1, s - 1], radius=int(s * 0.22), fill=BG)
    pad, gap = s * 0.2, s * 0.05
    cell = (s - 2 * pad - 2 * gap) / 3
    for i, c in enumerate(CELLS):
        x = pad + (i % 3) * (cell + gap)
        y = pad + (i // 3) * (cell + gap)
        d.rounded_rectangle([x, y, x + cell, y + cell], radius=int(cell * 0.22), fill=c)
    return img.resize((size, size), Image.LANCZOS)


def main():
    res = ROOT / "android/app/src/main/res"
    for folder, px in {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}.items():
        draw(px).save(res / f"mipmap-{folder}/ic_launcher.png")
    sizes = [16, 20, 24, 32, 40, 48, 64, 128, 256]
    big = draw(256)
    big.save(ROOT / "windows/runner/resources/app_icon.ico", sizes=[(n, n) for n in sizes])
    (ROOT / "assets").mkdir(exist_ok=True)
    big.save(ROOT / "assets/tray_icon.ico", sizes=[(16, 16), (20, 20), (24, 24), (32, 32), (48, 48)])
    draw(512).save(ROOT / "assets/icon_512.png")
    draw(1024, full_bleed=True).save(ROOT / "assets/icon_1024_square.png")  # macOS/iOS, OS adds the mask
    # macOS: the icon art sits inside a ~10% margin, like other Mac app icons.
    mac = ROOT / "macos/Runner/Assets.xcassets/AppIcon.appiconset"
    for px in [16, 32, 64, 128, 256, 512, 1024]:
        canvas = Image.new("RGBA", (px, px), (0, 0, 0, 0))
        inner = round(px * 0.8)
        canvas.alpha_composite(draw(inner), ((px - inner) // 2, (px - inner) // 2))
        canvas.save(mac / f"app_icon_{px}.png")
    # iPhone: one full-bleed 1024 icon without transparency (App Store rule); iOS adds the
    # rounded corners and makes the smaller sizes itself.
    ios = ROOT / "ios/Runner/Assets.xcassets/AppIcon.appiconset"
    for old in ios.glob("*.png"):
        old.unlink()
    draw(1024, full_bleed=True).convert("RGB").save(ios / "Icon-App-1024x1024@1x.png")
    contents = {
        "images": [{"filename": "Icon-App-1024x1024@1x.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"}],
        "info": {"author": "xcode", "version": 1},
    }
    (ios / "Contents.json").write_text(json.dumps(contents, indent=2) + chr(10), newline=chr(10))
    print("icons written")


if __name__ == "__main__":
    main()
