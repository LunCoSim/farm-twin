"""Illustrative farm geometry. Input boundary and probe stay in the original projected frame."""

import itertools
import math
from collections import defaultdict
from random import Random

import shapely
from shapely.geometry import LineString, Polygon, box

import farmyard
import cenej

# Linear diffuse tints, grouped into shared USD meshes to keep scene startup bounded.
PALETTE = {
    "Plaster": (.88, .683, .432),
    "Stone": (.426, .355, .272),
    "Ivory": (.933, .876, .701),
    "Brick": (.391, .084, .041),
    "Copper": (.682, .162, .053),
    "Terracotta": (.554, .104, .048),
    "Sage": (.078, .269, .201),
    "Shutter": (.019, .112, .098),
    "Glaze": (.103, .244, .292),
    "Flowers": (.858, .024, .031),
    "Oak": (.391, .177, .055),
    "Timber": (.292, .119, .037),
    "Forest": (0.036, 0.105, 0.035),
    "Leaf": (0.07, 0.20, 0.043),
    "Tip": (0.23, 0.39, 0.066),
    "Lime": (0.34, 0.47, 0.07),
    "Verge": (0.075, 0.19, 0.035),
    "VergeDry": (0.33, 0.29, 0.11),
    "Loam": (0.20, 0.103, 0.047),
    "Tilled": (0.32, 0.184, 0.076),
    "Soil": (0.135, 0.098, 0.072),  # the inspection field's display colour; scene/shaders/farm_soil.wesl draws it
    "Lane": (0.51, 0.40, 0.245),
    "Track": (0.65, 0.542, 0.355),
    "Shadow": (0.042, 0.064, 0.028),
    "Wood": (0.155, 0.084, 0.042),
    "Rail": (0.50, 0.32, 0.137),
    "Pipe": (0.015, 0.047, 0.055),
    "Main": (0.024, 0.39, 0.48),
    "Chrome": (0.42, 0.49, 0.48),
    "Tin": (0.21, 0.26, 0.285),
    "Cream": (0.87, 0.79, 0.59),
    "Roof": (0.52, 0.076, 0.028),
    "Clay": (0.795, 0.177, 0.055),
    "Glass": (0.04, 0.13, 0.175),
    "Tyre": (0.014, 0.016, 0.019),
    "Cab": (0.015, 0.405, 0.117),
    "Gold": (0.97, 0.60, 0.04),
    "Sensor": (0.04, 0.90, 0.94),
    "White": (0.98, 0.98, 0.91),
}


# Ground covers drawn with a tiled CC0 photograph: material -> (scene/textures stem, tile size in metres).
# Each map is tinted so its mean matches the PALETTE colour; 3D objects use separate, untextured names.
GROUND = {
    "Loam": ("farm_soil", 4.0),
    "Tilled": ("farm_soil", 4.0),
    "Lane": ("gravel_road", 5.0),
    "Track": ("gravel_road", 5.0),
}


# Materials drawn by a Twin shader: material -> scene/shaders stem. Its inputs come from `Farm.shader_inputs`.
SHADED = {"Soil": "farm_soil"}
# Soil ridges of the inspection field: row pitch (m) and the ridge relief above the furrow bottom (m).
RIDGE_PITCH, RIDGE_RELIEF = 1.75, 0.22


# Textured cards: material -> (scene/textures stem, tint, cut out by texture alpha).
CARDS = {
    "Crown": ("foliage_clump", (1.0, 1.0, 1.0), True),
    "CrownShade": ("foliage_clump", (0.62, 0.66, 0.6), True),
}


class FieldFrame:
    """Use the longest side of the minimum rectangle as the row direction."""

    def __init__(self, ring):
        rect = Polygon(ring).minimum_rotated_rectangle
        corners = list(rect.exterior.coords)
        a, b = max(itertools.pairwise(corners), key=lambda pair: math.dist(*pair))
        if a[1] > b[1]:
            a, b = b, a
        self.x, self.z = rect.centroid.coords[0]
        self.length = math.dist(a, b)
        self.s = (b[0] - a[0]) / self.length
        self.c = (b[1] - a[1]) / self.length
        self.field = Polygon([self.local(x, z) for x, z in ring])
        self.west, self.north, self.east, self.south = self.field.bounds

    def local(self, x, z):
        dx, dz = x - self.x, z - self.z
        return dx * self.c - dz * self.s, dx * self.s + dz * self.c

    def point(self, x, y, z):
        return (
            round(self.x + x * self.c + z * self.s, 3),
            round(y, 3),
            round(self.z + z * self.c - x * self.s, 3),
        )

    def row_spacing(self, pitch):
        """How many rows fit across the field, and their actual spacing."""
        count = min(100, max(1, round((self.east - self.west) / pitch)))
        return count, (self.east - self.west) / count

    def rows(self, pitch):
        count, _ = self.row_spacing(pitch)
        for i in range(count):
            x = self.west + (i + 0.5) * (self.east - self.west) / count
            cut = self.field.intersection(LineString([(x, self.north - 1), (x, self.south + 1)]))
            for part in getattr(cut, "geoms", (cut,)):
                if part.geom_type == "LineString" and part.length > 6:
                    yield i, x, part.bounds[1] + 1.6, part.bounds[3] - 1.6


class Farm(FieldFrame):
    def __init__(self, ring):
        super().__init__(ring)
        self.rng = Random(41)
        self.groups = defaultdict(lambda: ([], []))
        self.cards = defaultdict(lambda: ([], [], []))

    def face(self, material, *points):
        vertices, faces = self.groups[material]
        faces.append(list(range(len(vertices), len(vertices) + len(points))))
        vertices.extend(self.point(*p) for p in points)

    def card(self, material, points, uvs):
        vertices, faces, coords = self.cards[material]
        faces.append(list(range(len(vertices), len(vertices) + len(points))))
        vertices.extend(self.point(*p) for p in points)
        coords.extend(uvs)

    def foliage(self, x, y, z, size, shade=False):
        """One leaf-clump card at a random yaw, tilted up to 50 degrees from vertical."""
        yaw, tilt, e = self.rng.uniform(0, math.pi), self.rng.uniform(-0.9, 0.9), size / 2
        ax, az = math.cos(yaw) * e, math.sin(yaw) * e
        ux, uy, uz = -math.sin(yaw) * math.sin(tilt) * e, math.cos(tilt) * e, math.cos(yaw) * math.sin(tilt) * e
        corners = [(-1, -1), (1, -1), (1, 1), (-1, 1)]
        self.card("CrownShade" if shade else "Crown",
                  [(x + i * ax + j * ux, y + j * uy, z + i * az + j * uz) for i, j in corners],
                  [((i + 1) / 2, (1 - j) / 2) for i, j in corners])

    def tile(self, m, x1, x2, z1, z2, y):
        self.face(m, (x1, y, z1), (x1, y, z2), (x2, y, z2), (x2, y, z1))

    def box(self, m, x, y, z, w, h, d, top=None):
        a, b, u, v, t = x - w / 2, x + w / 2, z - d / 2, z + d / 2, y + h
        self.tile(top or m, a, b, u, v, t)
        for (i, j), (k, l) in [((a, u), (a, v)), ((a, v), (b, v)), ((b, v), (b, u)), ((b, u), (a, u))]:
            self.face(m, (i, y, j), (k, y, l), (k, t, l), (i, t, j))

    def tube(self, m, x, y, z, r, h, cap=None, sides=10, axle=False):
        def point(i, t):
            dx = r * math.cos(math.tau * i / sides)
            dz = r * math.sin(math.tau * i / sides)
            return (x + t, y + dx, z + dz) if axle else (x + dx, y + t, z + dz)

        for i in range(sides):
            self.face(m, point(i, 0), point(i, h), point(i + 1, h), point(i + 1, 0))
        self.face(cap or m, *(point(i, h) for i in reversed(range(sides))))
        if axle:
            self.face(cap or m, *(point(i, 0) for i in range(sides)))

    def shadow(self, x, z, r):
        """A soft contact patch under an object; `r` is roughly its half height.

        Real cascaded shadows are too faint at overview distance. The patch is round and centred, so it stays
        right wherever the sun is.
        """
        self.face("Shadow", *((x + r * math.cos(i * math.pi / 4), 0.045, z + r * math.sin(i * math.pi / 4))
                              for i in range(7, -1, -1)))

    def tree(self, x, z, h):
        self.shadow(x, z, h * 0.36)
        self.box("Wood", x, 0, z, 0.62, h * 0.58, 0.62)
        # A dark faceted core keeps the crown solid; leaf-clump cards give it a broken, leafy outline.
        n, r = 6, h * self.rng.uniform(0.21, 0.36) * 0.6
        band = [
            (
                x + r * math.cos(i * math.tau / n),
                h * self.rng.uniform(0.45, 0.66),
                z + r * math.sin(i * math.tau / n),
            )
            for i in range(n)
        ]
        crown = [
            (
                x + r * 0.72 * math.cos((i + 0.25) * math.tau / n),
                h * 0.81,
                z + r * 0.72 * math.sin((i + 0.25) * math.tau / n),
            )
            for i in range(n)
        ]
        for i in range(n):
            self.face("Forest", (x, h * 0.24, z), band[i - 1], band[i])
            self.face("Leaf" if i in (3, 4, 5) else "Forest", band[i - 1], crown[i - 1], crown[i], band[i])
            self.face("Forest", crown[i - 1], (x - 0.2 * r, h * 0.92, z), crown[i])
        spread = r / 0.6
        for _ in range(26):
            a, d = self.rng.uniform(0, math.tau), spread * math.sqrt(self.rng.random()) * 0.85
            y = h * self.rng.uniform(0.5, 0.9)
            self.foliage(x + d * math.cos(a), y, z + d * math.sin(a), spread * self.rng.uniform(1.0, 1.4),
                         shade=y < h * 0.62)

    def soil_floor(self):
        """Level soil where the ridges do not reach: the headlands at the ends of the rows.

        Pixels of the field are shaded once: the soil shader is the costly part of a field view, and the floor no
        longer lies under the ridges.
        """
        half = self.row_spacing(RIDGE_PITCH)[1] / 2
        rows = shapely.union_all([box(x - half, u, x + half, v) for _, x, u, v in self.rows(RIDGE_PITCH)])
        floor = self.field.difference(rows)
        for triangle in shapely.constrained_delaunay_triangles(floor).geoms:
            corners = [(x, 0.06, z) for x, z in triangle.exterior.coords[:3]]
            # Face up (+Y) in the world frame, where the scene reads its normals.
            (ax, _, az), (bx, _, bz), (cx, _, cz) = (self.point(*c) for c in corners)
            if (bz - az) * (cx - bx) - (bx - ax) * (cz - bz) < 0:
                corners.reverse()
            self.face("Soil", *corners)

    def shader_inputs(self, name):
        """The `inputs:` of a SHADED material: for the soil, where its ridge crests run in the world frame."""
        assert name == "Soil", name
        _, pitch = self.row_spacing(RIDGE_PITCH)
        # Local x is the world position dotted with (c, -s), less the frame origin's own projection.
        offset = self.west + pitch / 2 + self.x * self.c - self.z * self.s
        return {"row_pitch": ("float", round(pitch, 4)), "row_across_x": ("float", round(self.c, 6)),
                "row_across_z": ("float", round(-self.s, 6)), "row_offset": ("float", round(offset, 3)),
                "ridge_height": ("float", RIDGE_RELIEF)}

    def verge(self, avoid=None):
        """A strip of uncut grass around the field, a ragged ridge 0.25-0.75 m tall just outside its edge.

        Runs of a few metres turn straw-coloured, as dry grass does in August. `avoid` is a world-frame polygon, such
        as the farmyard, that the strip leaves open.
        """
        rng, step, half = Random(57), 0.8, 0.45
        blocked = Polygon([self.local(x, z) for x, z in avoid]).buffer(3) if avoid else None
        line = self.field.buffer(1.0, join_style="mitre").exterior
        count = int(line.length / step)
        points = [line.interpolate(i * step) for i in range(count + 1)]
        material, tops = "Verge", [rng.uniform(0.25, 0.75) for _ in points]
        for i, (a, b) in enumerate(itertools.pairwise(points)):
            if i % 6 == 0:
                material = "VergeDry" if rng.random() < 0.25 else "Verge"
            if blocked is not None and (blocked.contains(a) or blocked.contains(b)):
                continue
            dx, dz = b.x - a.x, b.y - a.y
            scale = half / math.hypot(dx, dz)
            nx, nz = -dz * scale, dx * scale
            for side in (-1, 1):
                slope = [(a.x + side * nx, 0.0, a.y + side * nz), (a.x, tops[i], a.y),
                         (b.x, tops[i + 1], b.y), (b.x + side * nx, 0.0, b.y + side * nz)]
                self.face(material, *(slope if side < 0 else slope[::-1]))  # both slopes face outward

    def landscape(self):
        """Illustrative farm lane and trees around the mapped field.

        The field's west and south edges are mapped field tracks and its north edge is the village
        gardens, so nothing is placed there; the farm lane runs down the unmapped east side.
        """
        a, b, u, v = self.west, self.east, self.north, self.south
        # Level with the collision ground.
        self.tile("Lane", b + 5, b + 13, u, v + 2, 0.0)
        for offset in (6, 10):
            self.tile("Track", b + offset, b + offset + 1.65, u, v + 2, 0.012)
        # Broadleaf trees line the far side of the lane.
        for i in range(17):
            z = u + (i + 0.15) * self.length / 17
            self.tree(b + 54 + self.rng.uniform(-2, 2), z + self.rng.uniform(-3, 3), self.rng.uniform(7, 15))

    def barn(self, x, z):
        farmyard.place(self, farmyard.barn_trim, x, z)
        self.box("Cream", x, 0, z, 16, 7, 29)
        for end in (-1, 1):
            self.face(
                "Cream", (x - 8, 7, z + 14.5 * end), (x + 8, 7, z + 14.5 * end), (x, 11, z + 14.5 * end)
            )
            self.box("Wood", x, 0.04, z + 14.6 * end, 8, 6, 0.22, "Rail")
            self.box("Rail", x, 0.04, z + 14.74 * end, 0.3, 6, 0.12)
            for offset in (-10, -4, 2, 8):
                self.box("Glass", x + 8 * end, 3.2, z + offset, 0.15, 2.2, 3.2)
            w = x + 9 * end
            for k in range(24):
                t = z - 15.6 + k * 1.3
                self.face(("Roof", "Terracotta", "Roof", "Brick")[k%4],
                          (x, 11.3, t), (w, 6.95, t), (w, 6.95, t+1.3), (x, 11.3, t+1.3))
                self.face("Copper", (x, 11.3, t), (w, 6.95, t),
                          (w, 7.04, t+.056), (x, 11.39, t+.056))
                self.face("Terracotta", (x, 11.39, t+.056), (w, 7.04, t+.056),
                          (w, 6.95, t+.112), (x, 11.3, t+.112))
        # Roof ridge, window trim and door braces on the front elevation.
        self.box("Clay", x, 11.2, z, 0.6, 0.25, 31.5)
        for sign in (-1, 1):
            self.box("Rail", x + sign * 4.1, 0, z + 14.78, 0.24, 6.25, 0.25)
            self.box("Rail", x + sign * 7.93, 0, z + 14.51, 0.28, 7.3, 0.27)
            for h in (0, 5.75):
                self.box("Rail", x + sign * 2, h, z + 14.78, 4, 0.25, 0.25)
            for offset in (-10, -4, 2, 8):
                self.box("White", x + sign * 8.12, 3.14, z + offset, 0.12, 2.3, 0.15)
                self.box("White", x + sign * 8.13, 4.24, z + offset, 0.12, 0.12, 3.25)
                self.box("Wood", x + sign * 8.1, 3.0, z + offset, 0.18, 0.2, 3.34)
            self.face(
                "Rail",
                (x + sign * 4, 0.25, z + 14.79),
                (x + sign * 4, 0.65, z + 14.79),
                (x + sign * 0.16, 5.86, z + 14.79),
                (x + sign * 0.16, 5.46, z + 14.79),
            )
            for k in range(3):
                self.box("Wood", x, 8 + k * 0.48, z + 14.56, 2 - k * 0.28, 0.25, 0.2)
        for k in range(6):
            self.box("Rail", x - 8.08, 0, z - 14 + k * 5.56, 0.15, 7, 0.16)

    def silo(self, tx, z, small=False):
        n, steps, bands = (12, 17, 4) if small else (20, 35, 7)
        self.tube("Tin", tx, 0, z, 4.3, 11.2, "Chrome", n)
        self.tube("Stone", tx, 0, z, 4.48, .42, sides=n)
        self.tube("Tin", tx, 13.54, z, .61, .64, "Chrome", 10)
        self.tube("Chrome", tx, 14.17, z, .815, .155)
        for step in range(steps):
            self.box("Chrome", tx, step * 11/steps + .42, z + 4.5, .766, .047, .066)
        for side in (-1, 1):
            self.box("Chrome", tx + side * .371, .25, z + 4.5, .068, 11.25, .094)
            for h in (1, 4, 7, 10.8):
                self.box("Tin", tx + side * .371, h, z + 4.335, .089, .084, .37)
        for j in range(bands):
            self.tube("Chrome", tx, (j+1)*11/bands, z, 4.353, .096, sides=n)
        for k in range(n):
            a, b = k * math.tau / n, (k + 1) * math.tau / n
            self.face(
                "Chrome" if k % 4 else "Tin",
                (tx, 14, z),
                (tx + 4.6 * math.cos(a), 11.2, z + 4.6 * math.sin(a)),
                (tx + 4.6 * math.cos(b), 11.2, z + 4.6 * math.sin(b)),
            )

    def mapped_yard(self, sites):
        """Batch the fitted shells into the same material meshes as the rest of the farm."""
        self.face("Lane", *((u, .03, v) for u, v in (self.local(x, z) for x, z in cenej.YARD)))
        for way, pose in sites.items():
            part = YardPart(self.groups, pose)
            if way == cenej.BARN:
                part.barn(0, 0)
            elif way == cenej.HOUSE:
                farmyard.place(part, farmyard.house, 0, 0)
            else:
                part.silo(0, 0, small=pose.sx < .75)
        props = YardPart(self.groups, cenej.SUPPLIES)
        farmyard.place(props, farmyard.supplies, 0, 0)

    def yard_trees(self, trees):
        for x, z, h, _ in trees:
            if cenej.near_yard(x, z) and not cenej.under_building(x, z):
                u, v = self.local(x, z)
                self.tree(u, v, h)

    def yard(self):
        x, z = self.east + 33, -self.length * 0.14
        self.tile("Lane", x - 20, x + 18, z - 28, z + 42, 0.005)
        self.tile("Tilled", x - 7, x + 13, z - 17, z + 18, 0.018)
        self.barn(x, z)
        farmyard.place(self, farmyard.house, x-14, z-1)
        farmyard.place(self, farmyard.supplies, x-6.35, z-15.85)
        for j in range(8):
            self.box("Stone", x-14, .005, z-9.56-j*.69, 1.76, .035, .632)
        for i in (-1, 1):
            tx = x + 6 * i
            self.silo(tx, z + 33)
        for i in range(22):
            self.box("Wood", x - 18 + i * 1.69, 0, z - 27, 0.24, 1.9, 0.24)
        for y in (0.55, 1.32):
            self.box("Rail", x, 0.0 + y, z - 27, 36, 0.2, 0.2)

    def crop(self, probe):
        # Bare tilled ridges, as Sentinel-2 shows the field on the scene date: a lit facet and a shaded one.
        # Ridges meet at the furrow bottoms, so together they cover the rows and nothing is drawn beneath them.
        taps, half = [], self.row_spacing(RIDGE_PITCH)[1] / 2
        for i, x, u, v in self.rows(RIDGE_PITCH):
            # Low ridges, so overlays lie on the land. Each quarter of a row has its own height; neighbouring quarters
            # meet at their mean, so the crest has no gaps.
            heights = [self.rng.uniform(0.16, 0.25) for _ in range(4)]
            ends = [heights[0], *((h1 + h2) / 2 for h1, h2 in itertools.pairwise(heights)), heights[-1]]
            for j in range(4):
                a, b = u + (v - u) * j / 4, u + (v - u) * (j + 1) / 4
                ha, hb = ends[j], ends[j + 1]
                self.face("Soil", (x - half, 0.07, a), (x - half, 0.07, b), (x, hb, b), (x, ha, a))
                self.face("Soil", (x, ha, a), (x, hb, b), (x + half, 0.07, b), (x + half, 0.07, a))
            if i % 5 == 2:
                taps.append((x, u))
                self.tile("Pipe", x - 0.41, x + 0.41, u, v, 0.262)
                self.tile("Main", x - 0.12, x + 0.12, u, v, 0.270)
                for k in range(1, 13):
                    t = u + (v - u) * k / 13
                    self.tile("Chrome", x - 0.51, x + 0.51, t - 0.48, t + 0.48, 0.278)
        # Pump station and intake beside the illustrated northern header.
        b, u = self.east, self.north
        taps.append((b + 3, u - 2))
        for (x1, z1), (x2, z2) in itertools.pairwise(taps):
            scale = 0.61 / math.hypot(x2 - x1, z2 - z1)
            dx, dz = -(z2 - z1) * scale, (x2 - x1) * scale
            self.face(
                "Main",
                (x1 + dx, 0.274, z1 + dz),
                (x1 - dx, 0.274, z1 - dz),
                (x2 - dx, 0.274, z2 - dz),
                (x2 + dx, 0.274, z2 + dz),
            )
        self.tube("Tin", b + 3, 0, u - 2, 2, 4.4, "Main")
        self.tube("Chrome", b + 3, 4.38, u - 2, 2.1, 0.3)
        self.box("Cab", b + 2, 0.12, u + 3, 2.8, 2.1, 3, "Cream")

    def station(self, probe):
        x, z = self.local(*probe)
        # A cutaway display mast, weatherproof enclosure, panel and beacon.
        self.tube("Chrome", x, 0, z, 0.17, 4.25)
        self.tube("Pipe", x, 0, z, 0.29, 2.45)
        self.box("White", x, 2.45, z, 0.95, 1.25, 0.7, "Chrome")
        self.box("Glass", x, 3, z + 0.36, 0.68, 0.38, 0.04)
        for offset in (-0.2, 0, 0.2):
            self.box("Sensor", x + offset, 2.72, z + 0.365, 0.11, 0.1, 0.05)
        self.box("Pipe", x + 0.58, 2.86, z, 0.14, 1.67, 0.16)
        self.tube("Sensor", x + 0.58, 4.48, z, 0.15, 0.28)
        self.box("Chrome", x, 4.12, z, 2.65, 0.12, 1.57)
        for i in range(5):
            for j in range(3):
                self.tile(
                    "Glass",
                    x - 1.27 + i * 0.51,
                    x - 0.8 + i * 0.51,
                    z - 0.71 + j * 0.48,
                    z - 0.27 + j * 0.48,
                    4.2,
                )
        for i in range(32):
            a, b = i * math.tau / 32, (i + 1) * math.tau / 32
            self.face(
                "Sensor",
                *(
                    (x + r * math.cos(t), 0.315, z + r * math.sin(t))
                    for r, t in [(5.5, a), (6.12, a), (6.12, b), (5.5, b)]
                ),
            )


class YardPart(Farm):
    """Local drawing frame for one mapped building. No field or random vegetation."""

    def __init__(self, groups, pose):
        self.groups = groups
        self.point = pose.point
