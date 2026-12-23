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

# Android 8 and later: the launcher cuts its own shape out of a 108 dp layer
# and shows the middle 72 dp, so the picture fills those and the rest is its
# background. Without this it sits shrunk on a white plate.
res = root / "app/android/app/src/main/res"
background = flat.getpixel((0, 0))
for density, scale in {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}.items():
    layer = Image.new("RGB", (round(108 * scale),) * 2, background)
    layer.paste(flat.resize((round(72 * scale),) * 2, Image.LANCZOS), (round(18 * scale),) * 2)
    layer.save(res / f"mipmap-{density}/ic_launcher_foreground.png")
(res / "mipmap-anydpi-v26").mkdir(exist_ok=True)
(res / "mipmap-anydpi-v26/ic_launcher.xml").write_text("""<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background"/>
    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>
</adaptive-icon>
""")
(res / "values/ic_launcher_background.xml").write_text(f"""<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="ic_launcher_background">#{"%02X%02X%02X" % background}</color>
</resources>
""")
