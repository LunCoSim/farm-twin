# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "pillow"]
# ///
"""Paint the cut-out foliage texture used by the farm's trees.

Writes one RGBA texture under scene/textures, deterministic from a fixed seed:
- foliage_clump.png: a clump of small leaves for tree crown cards, lit from the top.

Alpha is the leaf coverage; the scene's materials cut it at `opacityThreshold`. Colour under transparent texels is
the mean leaf colour, so mip levels do not darken leaf edges. Colours are sRGB, aimed at measured leaf albedo
(linear green reflectance around 0.1).
"""

import math
from pathlib import Path
from random import Random

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[1]
SUPERSAMPLE = 2


def finish(image, size, path):
    image = image.resize(size, Image.Resampling.LANCZOS)
    rgba = np.asarray(image, dtype=np.float32)
    alpha = rgba[..., 3:] / 255
    mean = (rgba[..., :3] * alpha).sum(axis=(0, 1)) / max(alpha.sum(), 1)
    # Un-premultiply against the transparent background so edges keep the leaf colour.
    rgb = np.where(alpha > 0.02, rgba[..., :3] / np.maximum(alpha, 0.02), mean)
    rgba[..., :3] = np.where(alpha > 0.5, rgba[..., :3], rgb * alpha + mean * (1 - alpha))
    rgba[..., 3:] = np.where(alpha > 0.5, 255, alpha * 255)
    Image.fromarray(np.clip(rgba + 0.5, 0, 255).astype(np.uint8), "RGBA").save(path)
    print(f"Saved {path} {size}")


def clump(rng, size=512):
    s = size * SUPERSAMPLE
    image = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    draw = ImageDraw.Draw(image)
    centre = s / 2
    lobes = [(rng.uniform(0, math.tau), rng.uniform(0.32, 0.46) * s) for _ in range(7)]
    for _ in range(4400):
        angle, radius = rng.uniform(0, math.tau), s * 0.47 * math.sqrt(rng.random())
        limit = max(r * (0.75 + 0.25 * math.cos(angle - a)) for a, r in lobes)
        if radius > limit:
            continue
        x, y = centre + radius * math.cos(angle), centre + radius * math.sin(angle)
        # Light from the top: upper leaves are brighter and yellower, lower and inner ones darker.
        light = 0.55 + 0.45 * (1 - y / s) + rng.uniform(-0.18, 0.18)
        light *= 0.8 + 0.2 * radius / (s * 0.47)
        green = rng.uniform(0.85, 1.15)
        colour = (int(np.clip(52 * light * rng.uniform(0.8, 1.25), 0, 255)),
                  int(np.clip(92 * light * green, 0, 255)),
                  int(np.clip(34 * light, 0, 255)), 255)
        length, width, turn = rng.uniform(16, 26) * SUPERSAMPLE, rng.uniform(7, 11) * SUPERSAMPLE, rng.uniform(0, math.tau)
        tip = (x + length * math.cos(turn), y + length * math.sin(turn))
        side = (-math.sin(turn) * width / 2, math.cos(turn) * width / 2)
        mid = (x + 0.45 * length * math.cos(turn), y + 0.45 * length * math.sin(turn))
        draw.polygon([(x, y), (mid[0] + side[0], mid[1] + side[1]), tip, (mid[0] - side[0], mid[1] - side[1])], fill=colour)
    return image.filter(ImageFilter.SMOOTH)


if __name__ == "__main__":
    rng = Random(7)
    out = ROOT / "scene/textures"
    finish(clump(rng), (512, 512), out / "foliage_clump.png")
