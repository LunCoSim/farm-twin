"""The homestead beside the demo field, in the notch at its north-west corner.

OpenStreetMap maps the house (way 1550906682) and a shed there; the barn, bins and yard stand
on the open plot between the field and the dirt track. Coordinates are metres east/south of the
Earth pack origin.
"""

import math
from dataclasses import dataclass

from shapely.geometry import Polygon

BARN = "barn"
HOUSE = 1550906682
BINS = ("bin-north", "bin-south")
DETAILED = {HOUSE}  # mapped footprints drawn in detail
TRACTOR = (-22.0, -45.0)
DRONE = (3.0, -42.0)  # at the field edge, beside the yard
BARN_AT = (-23.0, -74.0)
BINS_AT = ((-38.0, -81.0), (-38.0, -71.0))
YARD = ((-43.0, -92.0), (-7.0, -92.0), (-10.0, -24.0), (-47.0, -24.0))  # gravel


def near_yard(x, z):
    return math.hypot(x-TRACTOR[0], z-TRACTOR[1]) < 40


def under_building(x, z, margin=5.0):
    """A mapped tree that would poke through the barn or a bin."""
    return (abs(x-BARN_AT[0]) < 8+margin and abs(z-BARN_AT[1]) < 15+margin
            or any(math.hypot(x-a, z-b) < 4+margin for a, b in BINS_AT))


@dataclass(frozen=True)
class Placement:
    x: float
    z: float
    yaw: float = 0
    sx: float = 1
    sy: float = 1
    sz: float = 1

    def point(self, x, y, z):
        c, s = math.cos(self.yaw), math.sin(self.yaw)
        return (round(self.x + x*self.sx*c + z*self.sz*s, 3), round(y*self.sy, 3),
                round(self.z + z*self.sz*c - x*self.sx*s, 3))


# As seen on current spring imagery, which the August satellite colours do not show.
# The crop around each point: dark green winter crops beside the field, bare soil beyond the south track.
SPRING_CROPS = (((-110.0, 100.0), "Winter"), ((120.0, 80.0), "Winter"), ((-20.0, 275.0), "Tilled"))
# Two tree strips reaching into the north end of the field, then the woodland east of them: (from, to, rows).
TREE_STRIPS = (((20.0, -93.0), (20.0, -66.0), 2), ((41.0, -94.0), (37.0, -64.0), 2))
WOODLAND = (98.0, -132.0, 146.0, -62.0)  # west, north, east, south


def spring_trees():
    """(x, z, height, radius) of the trees above, the same on every build."""
    jitter = lambda i, scale: (math.sin(i * 12.9898) * 43758.5453 % 1 - 0.5) * scale
    trees, i = [], 0
    for (ax, az), (bx, bz), rows in TREE_STRIPS:
        for k in range(9):
            for row in range(rows):
                t, i = k / 8, i + 1
                trees.append((ax + (bx - ax) * t + (row - (rows - 1) / 2) * 3.0 + jitter(i, 2.0),
                              az + (bz - az) * t + jitter(i + 7, 2.0), 5.0 + jitter(i + 3, 2.0), 2.0 + jitter(i + 5, 0.8)))
    west, north, east, south = WOODLAND
    for x in range(int(west), int(east), 7):
        for z in range(int(north), int(south), 7):
            i += 1
            trees.append((x + jitter(i, 4.0), z + jitter(i + 7, 4.0), 8.0 + jitter(i + 3, 4.0), 4.0 + jitter(i + 5, 1.5)))
    return trees


SUPPLIES = Placement(-13.0, -54.0)
YAW = -0.08743973796984737  # the field's own bearing


def placements(source):
    """Detailed shells: the house on its mapped footprint, barn and bins on the open plot."""
    house = next((b for b in source["buildings"] if b.get("osm_way") == HOUSE), None)
    if house is None:
        raise ValueError(f"Missing Čenej house way {HOUSE}. Rebuild the OSM surroundings.")
    x, z = Polygon(house["rings"][0]).centroid.coords[0]
    # The veranda opens south, toward the yard approach.
    result = {HOUSE: Placement(x, z, YAW+math.pi), BARN: Placement(*BARN_AT, YAW)}
    for name, (bx, bz) in zip(BINS, BINS_AT):
        result[name] = Placement(bx, bz, 0, .7, .7, .7)
    return result
