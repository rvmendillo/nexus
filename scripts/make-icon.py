#!/usr/bin/env python3
"""Renders the NEXUS brand icon set (light, dark, tinted) and the launch logo.

Design: a luminous core orb inside a constellation that traces an abstract "N"
(three connected stars), on a deep-space indigo-to-violet field. Rendered at 4x and
downsampled for clean anti-aliasing.
"""
import math, os, random, sys
from PIL import Image, ImageDraw, ImageFilter, ImageChops

OUT = sys.argv[1] if len(sys.argv) > 1 else "App/Resources/Assets.xcassets"
S = 1024
K = 4
W = S * K

def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(len(a)))

def radial(size, center, radius, inner, outer):
    img = Image.new("RGBA", (size, size))
    px = img.load()
    cx, cy = center
    for y in range(size):
        for x in range(size):
            d = math.hypot(x - cx, y - cy) / radius
            t = min(1.0, d)
            px[x, y] = lerp(inner, outer, t * t * (3 - 2 * t))
    return img

def background(dark=False):
    small = 256
    top = (10, 14, 46, 255) if not dark else (3, 5, 18, 255)
    mid = (49, 25, 112, 255) if not dark else (22, 12, 58, 255)
    img = Image.new("RGBA", (small, small))
    px = img.load()
    for y in range(small):
        for x in range(small):
            t = (x * 0.35 + y * 0.65) / small
            c = lerp(top, mid, min(1, t))
            px[x, y] = c
    glow = radial(small, (small * 0.62, small * 0.36), small * 0.75,
                  (40, 210, 255, 150) if not dark else (30, 150, 220, 110), (0, 0, 0, 0))
    img = Image.alpha_composite(img, glow)
    glow2 = radial(small, (small * 0.25, small * 0.85), small * 0.6, (190, 70, 255, 120), (0, 0, 0, 0))
    img = Image.alpha_composite(img, glow2)
    return img.resize((W, W), Image.BICUBIC)

def star_field(draw, rng, count, alpha):
    for _ in range(count):
        x, y = rng.uniform(0, W), rng.uniform(0, W)
        r = rng.uniform(1.2, 3.6) * K
        a = int(rng.uniform(0.25, 1.0) * alpha)
        draw.ellipse((x - r, y - r, x + r, y + r), fill=(220, 235, 255, a))

NODES = [(0.27, 0.70), (0.27, 0.30), (0.50, 0.50), (0.73, 0.70), (0.73, 0.30)]
EDGES = [(0, 1), (1, 2), (2, 3), (3, 4), (0, 2), (2, 4)]

def constellation(layer_size, tinted=False):
    lines = Image.new("RGBA", (layer_size, layer_size), (0, 0, 0, 0))
    d = ImageDraw.Draw(lines)
    pts = [(x * layer_size, y * layer_size) for x, y in NODES]
    for a, b in EDGES:
        major = (a, b) in [(0, 1), (1, 2), (2, 3), (3, 4)]
        width = int((30 if major else 12) * K)
        col = (255, 255, 255, 255) if tinted else ((120, 230, 255, 255) if major else (170, 140, 255, 200))
        d.line([pts[a], pts[b]], fill=col, width=width, joint="curve")
    glow = lines.filter(ImageFilter.GaussianBlur(18 * K))
    out = Image.alpha_composite(glow, lines)
    nd = ImageDraw.Draw(out)
    for i, (x, y) in enumerate(pts):
        r = (64 if i == 2 else 40) * K
        col = (255, 255, 255, 255)
        nd.ellipse((x - r, y - r, x + r, y + r), fill=col)
        if not tinted:
            ring = (110, 225, 255, 255) if i != 2 else (255, 200, 120, 255)
            nd.ellipse((x - r * 0.62, y - r * 0.62, x + r * 0.62, y + r * 0.62), fill=ring)
    return out

def core_glow(layer_size):
    g = Image.new("RGBA", (layer_size, layer_size), (0, 0, 0, 0))
    d = ImageDraw.Draw(g)
    cx = cy = layer_size * 0.5
    for i, (rad, a) in enumerate([(300, 40), (220, 70), (150, 110)]):
        r = rad * K
        d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=(255, 190, 120, a))
    return g.filter(ImageFilter.GaussianBlur(40 * K))

def orbit(layer_size, tinted=False):
    o = Image.new("RGBA", (layer_size, layer_size), (0, 0, 0, 0))
    d = ImageDraw.Draw(o)
    cx = cy = layer_size / 2
    rx, ry = 430 * K, 170 * K
    box = (cx - rx, cy - ry, cx + rx, cy + ry)
    col = (255, 255, 255, 150) if tinted else (140, 220, 255, 130)
    d.ellipse(box, outline=col, width=7 * K)
    o = o.rotate(-28, resample=Image.BICUBIC, center=(cx, cy))
    return o

def render(kind):
    rng = random.Random(7)
    if kind == "tinted":
        base = Image.new("RGBA", (W, W), (0, 0, 0, 255))
        base = Image.alpha_composite(base, orbit(W, True))
        base = Image.alpha_composite(base, constellation(W, True))
        img = base.convert("L").convert("RGBA")
    else:
        dark = kind == "dark"
        base = background(dark)
        sf = Image.new("RGBA", (W, W), (0, 0, 0, 0))
        star_field(ImageDraw.Draw(sf), rng, 140, 220 if not dark else 170)
        base = Image.alpha_composite(base, sf)
        base = Image.alpha_composite(base, core_glow(W))
        base = Image.alpha_composite(base, orbit(W))
        base = Image.alpha_composite(base, constellation(W))
        img = base
    return img.resize((S, S), Image.LANCZOS).convert("RGB")

def launch_logo():
    size = 600 * K
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    img = Image.alpha_composite(img, core_glow(size))
    img = Image.alpha_composite(img, constellation(size))
    return img.resize((600, 600), Image.LANCZOS)

def main():
    icon_dir = os.path.join(OUT, "AppIcon.appiconset")
    os.makedirs(icon_dir, exist_ok=True)
    render("light").save(os.path.join(icon_dir, "AppIcon.png"), optimize=True)
    render("dark").save(os.path.join(icon_dir, "AppIcon-Dark.png"), optimize=True)
    render("tinted").save(os.path.join(icon_dir, "AppIcon-Tinted.png"), optimize=True)
    with open(os.path.join(icon_dir, "Contents.json"), "w") as f:
        f.write("""{
  "images" : [
    { "filename" : "AppIcon.png", "idiom" : "universal", "platform" : "ios", "size" : "1024x1024" },
    { "appearances" : [ { "appearance" : "luminosity", "value" : "dark" } ], "filename" : "AppIcon-Dark.png", "idiom" : "universal", "platform" : "ios", "size" : "1024x1024" },
    { "appearances" : [ { "appearance" : "luminosity", "value" : "tinted" } ], "filename" : "AppIcon-Tinted.png", "idiom" : "universal", "platform" : "ios", "size" : "1024x1024" }
  ],
  "info" : { "author" : "xcode", "version" : 1 }
}
""")
    logo_dir = os.path.join(OUT, "LaunchLogo.imageset")
    os.makedirs(logo_dir, exist_ok=True)
    logo = launch_logo()
    logo.save(os.path.join(logo_dir, "LaunchLogo@3x.png"), optimize=True)
    logo.resize((400, 400), Image.LANCZOS).save(os.path.join(logo_dir, "LaunchLogo@2x.png"), optimize=True)
    with open(os.path.join(logo_dir, "Contents.json"), "w") as f:
        f.write("""{
  "images" : [
    { "idiom" : "universal", "scale" : "1x" },
    { "filename" : "LaunchLogo@2x.png", "idiom" : "universal", "scale" : "2x" },
    { "filename" : "LaunchLogo@3x.png", "idiom" : "universal", "scale" : "3x" }
  ],
  "info" : { "author" : "xcode", "version" : 1 }
}
""")
    print("icons written to", OUT)

if __name__ == "__main__":
    main()
