#!/usr/bin/env python3
"""Makes every platform's icons from design/icon/icon-1024.png (needs Pillow)."""
import json
import pathlib

from PIL import Image, ImageDraw

root = pathlib.Path(__file__).resolve().parent.parent
src = Image.open(root / "design/icon/icon-1024.png").convert("RGBA")
flat = Image.new("RGB", src.size, src.getpixel((512, 40))[:3])
flat.paste(src, mask=src.getchannel("A"))


def save(img, size, path):
    img.resize((size, size), Image.LANCZOS).save(path)


ios = root / "app/ios/Runner/Assets.xcassets/AppIcon.appiconset"
for i in json.loads((ios / "Contents.json").read_text())["images"]:
    # Apple refuses an iOS icon with transparency.
    save(flat, round(float(i["size"].split("x")[0]) * int(i["scale"][0])), ios / i["filename"])

# macOS draws the icon as it is, so it carries its own margin and corners.
mac = Image.new("RGBA", (1024, 1024))
mask = Image.new("L", (1024 * 2, 1024 * 2))
ImageDraw.Draw(mask).rounded_rectangle((200, 200, 1847, 1847), 370, fill=255)
body = Image.new("RGBA", (1024, 1024))
body.paste(flat.resize((824, 824), Image.LANCZOS), (100, 100))
mac.paste(body, mask=mask.resize((1024, 1024), Image.LANCZOS))
for f in (root / "app/macos/Runner/Assets.xcassets/AppIcon.appiconset").glob("app_icon_*.png"):
    save(mac, int(f.stem.rsplit("_", 1)[1]), f)

for density, size in {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}.items():
    save(flat, size, root / f"app/android/app/src/main/res/mipmap-{density}/ic_launcher.png")
