#!/usr/bin/env python3
"""Draws the icon, a carrier pigeon, as design/icon/icon.svg and its PNGs
(needs Pillow), and as Android's notification icon. Then run icons.py."""
import pathlib

from PIL import Image, ImageDraw

root = pathlib.Path(__file__).resolve().parent.parent
NAVY, BLUE, AMBER, CREAM = "#171B3A", "#3E4787", "#FFB02E", "#FFF1D6"

# Each is a start and then curves (three points) or lines (one point).
FAR_WING = ((560, 470), [((590, 330), (650, 210), (760, 130)), ((790, 250), (770, 370), (700, 470))])
BODY = ((132, 668), [((250, 610), (330, 560), (400, 500)), ((480, 420), (610, 400), (688, 352)),
                     ((716, 268), (850, 254), (872, 364)), ((934, 390),), ((872, 416),),
                     ((872, 630), (670, 770), (440, 716)), ((350, 728), (260, 742), (166, 772)), ((248, 694),)])
WING = ((398, 566), [((300, 440), (262, 290), (300, 150)), ((480, 210), (676, 330), (690, 520)),
                     ((640, 632), (490, 660), (398, 566))])
FEATHERS = [((430, 326), (586, 452)), ((456, 446), (570, 538))]
EYE = (790, 350, 24)
LEG = ((560, 720), (520, 806))
SCROLL = ((452, 818), (590, 818))


def path(shape, scale=1.0):
    n = lambda p: ",".join(f"{v * scale:.4g}" for v in p)
    start, parts = shape
    return f"M{n(start)} " + " ".join(("C" if len(p) == 3 else "L") + " ".join(map(n, p)) for p in parts) + " Z"


def points(shape):
    at, parts = shape
    out = [at]
    for p in parts:
        if len(p) == 3:
            for i in range(1, 81):
                t = i / 80
                k = ((1 - t) ** 3, 3 * (1 - t) ** 2 * t, 3 * (1 - t) * t * t, t ** 3)
                out.append(tuple(sum(a * b[c] for a, b in zip(k, (at, *p))) for c in (0, 1)))
        else:
            out.append(p[0])
        at = p[-1]
    return out


line = lambda ends, width, color: (
    f'<path d="M{ends[0][0]} {ends[0][1]} L{ends[1][0]} {ends[1][1]}" stroke="{color}" stroke-width="{width}" stroke-linecap="round"/>')
svg = "\n".join([
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">',
    f'<rect width="1024" height="1024" fill="{NAVY}"/>',
    f'<path d="{path(FAR_WING)}" fill="{BLUE}"/>',
    line(LEG, 26, AMBER), line(SCROLL, 76, AMBER), line(((522, 780), (522, 856)), 18, NAVY).replace("round", "butt"),
    f'<path d="{path(BODY)}" fill="{CREAM}"/>',
    f'<path d="{path(WING)}" fill="{AMBER}"/>',
    *(line(f, 28, NAVY) for f in FEATHERS),
    f'<circle cx="{EYE[0]}" cy="{EYE[1]}" r="{EYE[2]}" fill="{NAVY}"/>', "</svg>", ""])
(root / "design/icon/icon.svg").write_text(svg)

S = 4
img = Image.new("RGB", (1024 * S, 1024 * S), NAVY)
d = ImageDraw.Draw(img)


def dot(x, y, r, color):
    d.ellipse([(x - r) * S, (y - r) * S, (x + r) * S, (y + r) * S], fill=color)


def stroke(ends, width, color, round_ends=True):
    d.line([(x * S, y * S) for x, y in ends], fill=color, width=width * S)
    if round_ends:
        for x, y in ends:
            dot(x, y, width / 2, color)


def fill(shape, color):
    d.polygon([(x * S, y * S) for x, y in points(shape)], fill=color)


fill(FAR_WING, BLUE)
stroke(LEG, 26, AMBER)
stroke(SCROLL, 76, AMBER)
stroke(((522, 780), (522, 856)), 18, NAVY, False)
fill(BODY, CREAM)
fill(WING, AMBER)
for f in FEATHERS:
    stroke(f, 28, NAVY)
dot(*EYE, NAVY)
for size in (1024, 192):
    img.resize((size, size), Image.LANCZOS).save(root / f"design/icon/icon-{size}.png")

# One colour, so the far wing is paler. The eye is a hole.
k = 24 / 1024
x, y, r = (v * k for v in EYE)
r *= 1.6
eye = f"M{x - r:.3f},{y:.3f}a{r:.3f},{r:.3f} 0,1 0 {2 * r:.3f},0a{r:.3f},{r:.3f} 0,1 0 {-2 * r:.3f},0z"
(root / "app/android/app/src/main/res/drawable/ic_notification.xml").write_text(f'''<!-- Made by scripts/draw_icon.py. -->
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="24dp" android:height="24dp" android:viewportWidth="24" android:viewportHeight="24">
    <group android:pivotX="12.3" android:pivotY="11" android:scaleX="1.2" android:scaleY="1.2">
        <path android:fillColor="#99FFFFFF" android:pathData="{path(FAR_WING, k)}" />
        <path android:fillColor="#FFFFFFFF" android:fillType="evenOdd" android:pathData="{path(BODY, k)} {eye}" />
        <path android:fillColor="#FFFFFFFF" android:pathData="{path(WING, k)}" />
    </group>
</vector>
''')
