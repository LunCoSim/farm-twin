"""Seat the rooftop sensors, their labels, the tractor and the drone on the homestead.

The barn's position lives in cenej.py. After changing it there, run this (and the
two authoring scripts in docs/rebuild.md) so everything standing on or beside it follows.

    uv run --no-project --with shapely python scripts/place_homestead.py
"""

import json
import math
import re
from pathlib import Path

import cenej
from farm_scene import FieldFrame

ROOT = Path(__file__).resolve().parents[1]

# Prim name -> (height, metres along the barn ridge from its middle; south is positive).
ON_BARN = {"WeatherBox": (11.36, -11.0), "WindMast": (11.36, -5.0), "WindArrow": (14.31, -5.0),
           "Anemometer": (11.36, 1.5), "RainGauge": (11.36, 9.5),
           "WindLabel": (15.96, -5.0), "StoreLabel": (7.2, 16.4)}


def barn_pose(manifest):
    frame = FieldFrame(manifest["field_ring_local_xz_m"])
    return cenej.Placement(*cenej.BARN_AT, math.atan2(frame.s, frame.c))


def barn_points(manifest):
    """World position of every part that rides on the barn."""
    pose = barn_pose(manifest)
    result = {}
    for name, (height, along) in ON_BARN.items():
        x, _, z = pose.point(0, 0, along)
        result[name] = (x, height, z)
    return result


def swap(text, pattern, value):
    text, count = re.subn(pattern, lambda m: m.group(1) + value, text, count=1, flags=re.S)
    if count != 1:
        raise ValueError(f"Nothing matches {pattern}")
    return text


def main():
    manifest = json.loads((ROOT / "data/earth/sources.json").read_text(encoding="utf-8"))
    yaw = f"{math.degrees(barn_pose(manifest).yaw):.2f}"

    path = ROOT / "scene/renke.usda"
    text = path.read_text(encoding="utf-8")
    for name, (x, y, z) in barn_points(manifest).items():
        block = rf'(def Xform "{name}".*?xformOp:translate = )'
        text = swap(text, block + r"\([^)]*\)", f"({x}, {y}, {z})")
        if name in ("WeatherBox", "Anemometer", "RainGauge"):
            text = swap(text, block[:-1] + r"[^\n]*\n\s*float xformOp:rotateY = )[-\d.]+", yaw)
    path.write_text(text, encoding="utf-8")

    (tx, tz), (dx, dz) = cenej.TRACTOR, cenej.DRONE
    path = ROOT / "scene/vehicles/vehicles.usda"
    text = path.read_text(encoding="utf-8")
    text = swap(text, r'(def Xform "Tractor" .*?xformOp:translate = )\([^)]*\)', f"({tx}, 1.5, {tz})")
    text = swap(text, r'(def Xform "Drone\w*".*?xformOp:translate = )\([^)]*\)', f"({dx}, 0.35, {dz})")
    path.write_text(text, encoding="utf-8")

    # The panels measure "from the yard" and "from home" from the parked positions.
    path = ROOT / "ui/dashboard.rhai"
    text = path.read_text(encoding="utf-8")
    text = swap(text, r"(let dx = )p\.position_x [-+] [\d.]+", f"p.position_x - {tx}".replace("- -", "+ "))
    text = swap(text, r"(let dz = )p\.position_z [-+] [\d.]+", f"p.position_z - {tz}".replace("- -", "+ "))
    east = f"(p.position_x - {dx})".replace("- -", "+ ")
    south = f"(p.position_z - {dz})".replace("- -", "+ ")
    text = swap(text, r"(home: tenth\(sqrt\()\(p\.position_x [^\n]*?\)\)(?= \+ \"? ?m)", f"{east} * {east} + {south} * {south}))")
    path.write_text(text, encoding="utf-8")

    print(f"Placed {len(ON_BARN)} barn parts, the tractor at {cenej.TRACTOR} and the drone at {cenej.DRONE}")


if __name__ == "__main__":
    main()
