# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "pillow"]
# ///
"""Paint the coarse ground grain used by the distant surrounding fields.

Writes scene/textures/field_grain_diff.jpg, deterministic from a fixed seed: a tileable, low-frequency mottle of
brightness and a slight warm/cool shift, like the uneven growth and soil moisture of a field seen from far away.

LunCoSim samples ground textures without mipmaps, so a texture seen from far away must not hold detail finer than a
screen pixel. The finest variation here spans eight texels; `surroundings_scene.FAR_GRAIN` stretches the 256-texel
tile over 320 m, so that is 10 m on the ground. Materials tint the texture so its mean matches each field's colour.
"""

from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
SIZE = 256
# Lattice periods across the tile, coarse to fine: features of 64, 32, 16 and 8 texels.
OCTAVES = (4, 8, 16, 32)
BRIGHTNESS = 0.16  # relative brightness swing
WARMTH = 0.05  # relative red-versus-blue swing
# Linear mean. Materials scale it to each field colour; the scene tint allows at most 3x, and bright stubble needs 2.1x.
MEAN = 0.3


def tileable_noise(rng):
    """Smooth value noise in [-1, 1] whose every octave wraps at the tile edge."""
    total = np.zeros((SIZE, SIZE))
    weight = 1.0
    for period in OCTAVES:
        lattice = rng.uniform(-1, 1, (period, period))
        t = np.arange(SIZE) * period / SIZE
        i0 = np.floor(t).astype(int)
        f = t - i0
        f = f * f * (3 - 2 * f)
        i1 = (i0 + 1) % period
        rows = lattice[i0][:, i0] * (1 - f)[None, :] + lattice[i0][:, i1] * f[None, :]
        rows_next = lattice[i1][:, i0] * (1 - f)[None, :] + lattice[i1][:, i1] * f[None, :]
        total += weight * (rows * (1 - f)[:, None] + rows_next * f[:, None])
        weight *= 0.5
    return total / np.abs(total).max()


def main():
    rng = np.random.default_rng(23)
    light, warm = tileable_noise(rng), tileable_noise(rng)
    linear = MEAN * (1 + BRIGHTNESS * light)[..., None] * (1 + WARMTH * warm[..., None] * np.array([1.0, 0.2, -1.0]))
    srgb = np.where(linear <= 0.0031308, linear * 12.92, 1.055 * np.power(linear, 1 / 2.4) - 0.055)
    path = ROOT / "scene/textures/field_grain_diff.jpg"
    Image.fromarray(np.round(srgb * 255).astype(np.uint8), "RGB").save(path, quality=92)
    print(f"Saved {path}")


if __name__ == "__main__":
    main()
