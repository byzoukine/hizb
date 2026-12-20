"""Dessine l'icône de l'app dans chaque thème : AppIcon (thème 0) et AppIcon-1 … AppIcon-6,
plus une petite copie de chacune pour l'écran de choix."""
import json, math, os, sys
import cairocffi as cairo

THEMES = [  # bg, hi, surf, gold, b1, onb, red, light
    (0x0D2C24, 0x18503F, 0x123A2F, 0xEBB246, 0xF4ECD9, 0x0D2C24, 0xEE7A5C, False),
    (0x0B0B0C, 0x2A2620, 0x1F1D1A, 0xE3C27A, 0xF7E3AD, 0x1B1609, 0xCFA752, False),
    (0x04231D, 0x0C5142, 0x0B3B30, 0xE6CB86, 0xF8E7B5, 0x06281F, 0xEE7A5C, False),
    (0xFBF4E2, 0xF0DFB8, 0xEFE2C4, 0x8C5F14, 0xA87828, 0xFFF8E6, 0xB43C23, True),
    (0xFFFFFF, 0xCFECEC, 0xE4F3F3, 0x0A7280, 0x16909F, 0xFFFFFF, 0xE0643C, True),
    (0x260812, 0x6B1A33, 0x48101F, 0xF0C39A, 0xFBDCBD, 0x330A17, 0xF29B78, False),
    (0xFDF3F0, 0xF6CFD0, 0xF8E0DE, 0x8F3D6B, 0xB65A86, 0xFFF5F2, 0xE0704F, True),
]

def rgb(v, a=1): return ((v >> 16 & 255) / 255, (v >> 8 & 255) / 255, (v & 255) / 255, a)
def mix(a, b, t): return tuple(x * (1 - t) + y * t for x, y in zip(rgb(a)[:3], rgb(b)[:3])) + (1,)

def star(c, cx, cy, r):
    for i in range(16):
        a = i * math.pi / 8
        q = r if i % 2 == 0 else r * 0.83
        (c.move_to if i == 0 else c.line_to)(cx + q * math.sin(a), cy - q * math.cos(a))
    c.close_path()

def draw(t, path, size=1024):
    bg, hi, surf, gold, b1, onb, red, light = t
    s = cairo.ImageSurface(cairo.FORMAT_RGB24, size, size)
    c = cairo.Context(s)
    c.scale(size / 1024, size / 1024)
    g = cairo.RadialGradient(512, 300, 0, 512, 512, 760)
    g.add_color_stop_rgba(0, *rgb(hi)); g.add_color_stop_rgba(1, *mix(bg, 0x000000, 0 if light else 0.15))
    c.set_source(g); c.paint()
    # Anneau de points.
    c.set_source_rgba(*rgb(gold))
    for i in range(60):
        a = i / 60 * 2 * math.pi
        c.arc(512 + 420 * math.sin(a), 512 - 420 * math.cos(a), 10, 0, 2 * math.pi); c.fill()
    # Étoile.
    star(c, 512, 512, 362)
    c.set_source_rgba(*(rgb(surf) if light else mix(bg, 0x000000, 0.25))); c.fill_preserve()
    c.set_source_rgba(*rgb(red)); c.set_line_width(16); c.set_line_join(cairo.LINE_JOIN_ROUND); c.stroke()
    star(c, 512, 512, 318)
    c.set_source_rgba(*rgb(gold, 0.45)); c.set_line_width(4); c.stroke()
    # Bouton et triangle.
    g = cairo.LinearGradient(0, 292, 0, 732)
    g.add_color_stop_rgba(0, *rgb(b1)); g.add_color_stop_rgba(1, *mix(b1, gold, 0.25))
    c.arc(512, 512, 220, 0, 2 * math.pi); c.set_source(g); c.fill()
    c.set_source_rgba(*rgb(onb))
    c.move_to(468, 420); c.line_to(468, 604); c.line_to(622, 512); c.close_path()
    c.set_line_width(26); c.set_line_join(cairo.LINE_JOIN_ROUND); c.fill_preserve(); c.stroke()
    s.write_to_png(path)

root = sys.argv[1]
for i, t in enumerate(THEMES):
    name = "AppIcon" if i == 0 else f"AppIcon-{i}"
    d = os.path.join(root, f"{name}.appiconset"); os.makedirs(d, exist_ok=True)
    draw(t, os.path.join(d, "icon.png"))
    json.dump({"images": [{"filename": "icon.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"}],
               "info": {"author": "xcode", "version": 1}}, open(os.path.join(d, "Contents.json"), "w"))
    d = os.path.join(root, f"IconPreview{i}.imageset"); os.makedirs(d, exist_ok=True)
    draw(t, os.path.join(d, "icon.png"), 180)
    json.dump({"images": [{"filename": "icon.png", "idiom": "universal"}], "info": {"author": "xcode", "version": 1}},
              open(os.path.join(d, "Contents.json"), "w"))
