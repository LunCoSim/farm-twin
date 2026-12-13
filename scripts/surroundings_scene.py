"""Low-poly geometry for the surroundings in data/earth/surroundings.json (OpenStreetMap + Sentinel-2).

Everything is in the Twin's local frame (+X grid east, +Y up, +Z grid south). Faces that should read as
separate facets keep their own vertices; flat ground shares them.
"""

import math
from collections import defaultdict
from random import Random

import shapely
import cenej

GROUND_Y = -0.4  # below the authored farm, which sits at and above y = 0
DETAIL_M = 750  # decorative stripes, bales and hedges only near the inspection field
# Ground photographs tile only this close to the farm. LunCoSim samples them without mipmaps, so farther away they
# shimmer. There the ground takes a coarse grain instead (`scripts/prepare_field_grain.py`), tinted to the same mean
# colour: its finest detail spans 10 m, so it stays steady at overview distances.
PHOTO_M = DETAIL_M
FAR_GRAIN = ("field_grain", 320.0)
# Fields of one crop differ in tone. Each field takes the tone of its Sentinel-2 brightness tercile within its crop:
# the mean brightness of that tercile, or these factors for a crop the August image does not show.
FIELD_TONES = (("Dim", 0.86), ("", 1.0), ("Bright", 1.14))
# Crop styles: base and row-stripe hues (linear) of each field, chosen from its Sentinel-2 colour. Each crop is drawn
# at the brightness Sentinel-2 measures for it; its own hue is kept, because the satellite's field means are greyed
# by haze (maize measures blue 0.05, where leaves reflect about 0.02).
CROPS = {
    "Maize": ((0.12, 0.29, 0.036), (0.07, 0.20, 0.043)),
    "Alfalfa": ((0.09, 0.27, 0.05), (0.17, 0.37, 0.07)),
    "Sunflower": ((0.36, 0.33, 0.045), (0.86, 0.6, 0.035)),
    "Meadow": ((0.145, 0.25, 0.052), (0.21, 0.32, 0.066)),
    "Wheat": ((0.44, 0.277, 0.069), (0.62, 0.405, 0.115)),
    "Stubble": ((0.56, 0.44, 0.21), (0.62, 0.405, 0.115)),
    "Tilled": ((0.14, 0.095, 0.062), (0.105, 0.07, 0.047)),  # chernozem, as the inspection field
    "Winter": ((0.022, 0.075, 0.040), (0.010, 0.040, 0.024)),
}
# Photographs tiled under the flat colours: material prefix -> (scene/textures stem, tile size in metres).
TEXTURES = {"CoverFarmyard": ("gravel_road", 5.0), "RoadTrack": ("gravel_road", 5.0)}
# Fields drawn by a Twin shader: tilled soil by scene/shaders/farm_soil.wesl, every other crop by field_crop.wesl.
# Canopy of each crop: the share of ground it hides seen from above, and its plant clump size in metres.
CANOPY = {"Maize": (0.9, 0.8), "Sunflower": (0.7, 0.9), "Alfalfa": (0.85, 0.3), "Meadow": (0.8, 0.25),
          "Winter": (0.55, 0.2), "Wheat": (0.6, 0.25), "Stubble": (0.65, 0.25), "Grass": (0.9, 0.2)}
COLOURS = {
    "Grass": (0.21, 0.32, 0.066),  # headlands between fields
    "RoadTrack": (0.40, 0.32, 0.21), "RoadStreet": (0.22, 0.21, 0.19), "RoadMain": (0.10, 0.10, 0.10),
    "Water": (0.04, 0.11, 0.13),
    "CoverForest": (0.035, 0.07, 0.025), "CoverOrchard": (0.08, 0.13, 0.045), "CoverFarmyard": (0.30, 0.26, 0.20),
    "CoverResidential": (0.09, 0.13, 0.05), "CoverIndustrial": (0.24, 0.24, 0.23), "CoverGrass": (0.10, 0.17, 0.05),
    "RoofOld": (0.38, 0.085, 0.04),
    "RoofFlat": (0.30, 0.29, 0.28),
    "Hay": (0.55, 0.40, 0.15),
}
for crop, (base, stripe) in CROPS.items():
    COLOURS["Field" + crop], COLOURS["Field" + crop + "Row"] = base, stripe
# Standing crops in mid-August, in metres: the canopy top is raised and its edge is a wall of stalks and leaves.
# Harvested, tilled and grazed fields stay at ground level.
CROP_HEIGHT = {"Maize": 2.3, "Sunflower": 1.7, "Alfalfa": 0.45}
# Inside a crop the light is filtered by the leaves above, so its edge is darker than its top.
CROP_EDGE = 0.5
# Tall crops stand in rows: near the farm each row is a ridge this high above the canopy top, so the sun lights one
# slope and shades the other.
ROW_RIDGE_M = 0.45
# Trees this close to the farm get two extra lobes on the crown, so it reads as clumps of foliage, not one dome.
LOBED_M = 300
for crop in CROP_HEIGHT:
    COLOURS["Field" + crop + "Edge"] = tuple(c * CROP_EDGE for c in CROPS[crop][0])
# A summer broadleaf crown's hue (linear). Sentinel-2's canopy mean sets its brightness; that mean averages in the
# shade between crowns, which is why its own hue reads as grey.
CROWN_HUE = (0.62, 1.0, 0.36)
# Crown materials: hue relative to CROWN_HUE and brightness gain over the Sentinel-2 canopy mean. Poplar and willow
# read olive, oak and ash deep green, and sunlit crowns brighter.
CROWNS = {"Canopy": ((1.0, 1.0, 1.0), 1.6), "CanopyLit": ((1.0, 1.0, 1.0), 2.1),
          "CanopyOlive": ((1.25, 1.0, 0.85), 1.8), "CanopyDeep": ((0.8, 1.0, 1.2), 1.3)}
# The underside of a crown is shaded by the leaves above it.
CROWN_UNDERSIDE = 0.55
# Village walls: plastered in a few slightly different whites and creams.
WALL_TINTS = {"Wall": (0.70, 0.64, 0.53), "WallCream": (0.74, 0.66, 0.48), "WallGrey": (0.60, 0.58, 0.54),
              "WallWhite": (0.78, 0.75, 0.70)}
# Clay tile roofs weather from bright terracotta to brown; older village houses keep the darkest.
ROOF_TINTS = {"Roof": (0.50, 0.11, 0.045), "RoofBright": (0.58, 0.15, 0.055), "RoofBrown": (0.33, 0.12, 0.06)}
LIFT = {"Grass": -0.05, "Row": 0.07, "Water": 0.02, "RoadTrack": 0.04, "RoadStreet": 0.05, "RoadMain": 0.06}
# Grass, orchard and forest areas lie inside village and farmyard areas; 1 cm apart so they do not flicker.
LIFT.update(dict.fromkeys(("CoverGrass", "CoverOrchard", "CoverForest"), 0.01))


def luminance(colour):
    r, g, b = colour
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def crop_style(colour, green_crop):
    """The crop a field's mean Sentinel-2 reflectance most likely shows in mid-August."""
    r, g, b = colour
    bright = luminance(colour)
    greenness = (g - r) / max(bright, 1e-4)
    if green_crop:
        return "Maize" if bright < 0.085 else "Alfalfa"
    if greenness > 0.0:
        return "Meadow" if bright > 0.095 else "Sunflower"
    if bright > 0.112:  # harvested cereal: dry stubble and straw
        return "Stubble" if (r - b) / bright > 0.55 else "Wheat"
    if greenness > -0.15:  # regrowth on stubble
        return "Meadow"
    return "Tilled"


class Surroundings:
    def __init__(self, data, mapped_yard=False, farm_field=None):
        """`farm_field` is the ring of the field the farm draws itself; the surroundings leave it open.

        `shaded` maps a material to (shader stem, crop), and `crop_gain` scales a crop's palette to its measured
        brightness.
        """
        self.data = data
        self.mapped_yard = mapped_yard
        self.colours = dict(COLOURS)
        self.textures = dict(TEXTURES)
        self.shaded = {}
        self.crop_gain = {}
        r, g, b = data["canopy"]
        brightness = (0.2126 * r + 0.7152 * g + 0.0722 * b) / (0.2126 * CROWN_HUE[0] + 0.7152 * CROWN_HUE[1]
                                                               + 0.0722 * CROWN_HUE[2])
        for name, (hue, gain) in CROWNS.items():
            crown = tuple(round(c * h * brightness * gain, 4) for c, h in zip(CROWN_HUE, hue))
            self.colours[name] = crown
        # Every crown and bush shares one underside: in its own shade the crown's tint no longer shows.
        self.colours["CanopyUnder"] = tuple(round(c * CROWN_UNDERSIDE, 4) for c in self.colours["Canopy"])
        self.colours["CanopyTrunk"] = (0.085, 0.062, 0.042)
        self.colours.update(WALL_TINTS)
        self.colours.update(ROOF_TINTS)
        self.groups = defaultdict(lambda: ([], []))
        self.keep_out = shapely.Polygon(data["keep_out"])
        # Half a metre inside the farm's own edge, so the two meet without a seam.
        self.farm_field = shapely.Polygon(farm_field).buffer(-0.5) if farm_field else None
        self.rng = Random(11)

    def face(self, material, *points):
        vertices, faces = self.groups[material]
        faces.append(list(range(len(vertices), len(vertices) + len(points))))
        vertices.extend(tuple(round(c, 1) for c in p) for p in points)

    def fill(self, material, rings, y):
        """A flat polygon with holes, triangulated; its vertices are shared."""
        vertices, faces = self.groups[material]
        index = {}
        for triangle in shapely.constrained_delaunay_triangles(shapely.Polygon(rings[0], rings[1:])).geoms:
            face = []
            for x, z in triangle.exterior.coords[:3]:
                key = (round(x, 1), round(z, 1))
                if key not in index:
                    index[key] = len(vertices)
                    vertices.append((key[0], round(y, 2), key[1]))
                face.append(index[key])
            faces.append(face)

    def unfarmed(self, area):
        """`area` less the farm's own field, as ring lists of its polygons."""
        if self.farm_field is not None:
            area = area.difference(self.farm_field)
        return [[list(part.exterior.coords)[:-1], *(list(hole.coords)[:-1] for hole in part.interiors)]
                for part in getattr(area, "geoms", [area]) if part.geom_type == "Polygon" and part.area > 1]

    def ground(self, base, rings, tone=("", 1.0)):
        """The material for one patch of ground: a shader, or a photograph near the farm and the coarse grain beyond."""
        name = base + tone[0]
        crop = base.removeprefix("Field")
        if base.startswith("Field") and crop in CROPS:
            self.shaded[name] = ("farm_soil" if crop == "Tilled" else "field_crop", crop)
        elif base in TEXTURES:
            far = math.hypot(*shapely.Polygon(rings[0]).centroid.coords[0]) > PHOTO_M
            name += "Far" if far else ""
            self.textures[name] = FAR_GRAIN if far else TEXTURES[base]
        self.colours[name] = tuple(round(c * tone[1], 4) for c in COLOURS[base])
        return name

    def shader_inputs(self, name):
        """The `inputs:` of a shaded material.

        Tilled soil here is drawn level, without ridges. A crop is a canopy over the soil, with colours chosen so that
        their cover-weighted mean is the field's colour: what the satellite sees from above.
        """
        stem, crop = self.shaded[name]
        colour = self.colours[name]
        tint = lambda gain: ("color3f", tuple(round(c * gain, 4) for c in colour))
        if stem == "farm_soil":
            return {"dry_color": tint(1.0), "wet_color": tint(0.4), "crust_color": tint(1.45),
                    "ridge_height": ("float", 0.0)}
        cover, clump = CANOPY[crop]
        soil = tuple(c * self.crop_gain.get("Tilled", 1.0) for c in COLOURS["FieldTilled"])
        canopy = tuple(round(max((m - (1 - cover) * g) / cover, 0.25 * m), 4) for m, g in zip(colour, soil))
        return {"canopy_color": ("color3f", canopy), "cover": ("float", cover),
                "gap_color": ("color3f", tuple(round(c, 4) for c in soil)), "clump_size": ("float", clump)}

    def field_tones(self):
        """Each field's crop and tone, from its Sentinel-2 colour and its brightness among the fields of its crop.

        A tone's factor takes the crop's palette hue to the mean measured brightness of its tercile, and
        `crop_gain` to the crop's mean. A field whose crop comes from the spring imagery takes its crop's middle tone.
        """
        styles, brightness = [], defaultdict(list)
        for field in self.data["fields"]:
            r, g, b = self.data["palette"][field["colour"]]
            crop = crop_style((r, g, b), field["crop"])
            spring = None
            if self.mapped_yard:
                shape = shapely.Polygon(field["rings"][0], field["rings"][1:])
                spring = next((c for p, c in cenej.SPRING_CROPS if shape.contains(shapely.Point(p))), None)
            styles.append((spring or crop, None if spring else luminance((r, g, b))))
            if not spring:
                brightness[crop].append(styles[-1][1])
        tones = {}
        for crop, values in brightness.items():
            values.sort()
            palette = luminance(CROPS[crop][0])
            self.crop_gain[crop] = sum(values) / len(values) / palette
            terciles = (values[:len(values) // 3], values[len(values) // 3:2 * len(values) // 3],
                        values[2 * len(values) // 3:])
            cuts = (values[len(values) // 3], values[2 * len(values) // 3])
            tones[crop] = cuts, [(name, sum(part) / len(part) / palette if part else self.crop_gain[crop])
                                 for (name, _), part in zip(FIELD_TONES, terciles)]
        result = []
        for crop, value in styles:
            if crop not in tones:
                result.append((crop, ("", self.crop_gain.get(crop, 1.0))))
            elif value is None:
                result.append((crop, ("", self.crop_gain[crop])))
            else:
                cuts, levels = tones[crop]
                result.append((crop, levels[(value >= cuts[0]) + (value >= cuts[1])]))
        return result

    def crop_edge(self, field, crop):
        """The wall of a standing crop around its raised top, along every ring of the field."""
        height = CROP_HEIGHT.get(crop)
        if height is None:
            return
        top = GROUND_Y + height
        for ring in field["rings"]:
            for (x1, z1), (x2, z2) in zip(ring, ring[1:] + ring[:1]):
                self.face("Field" + crop + "Edge",
                          (x1, GROUND_Y, z1), (x2, GROUND_Y, z2), (x2, top, z2), (x1, top, z1))

    def field_detail(self, field, crop):
        """Row stripes along the field's long axis, and bales on stubble."""
        area = shapely.Polygon(field["rings"][0], field["rings"][1:]).buffer(-1).difference(self.keep_out)
        if area.is_empty or area.area < 1500 or math.hypot(*area.centroid.coords[0]) > DETAIL_M:
            return
        box = list(area.minimum_rotated_rectangle.exterior.coords)
        (ax, az), (bx, bz) = max([(box[i], box[i + 1]) for i in range(2)], key=lambda e: math.dist(*e))
        length = math.dist((ax, az), (bx, bz))
        ux, uz = (bx - ax) / length, (bz - az) / length
        cx, cz = area.centroid.coords[0]
        reach = max(area.bounds[2] - area.bounds[0], area.bounds[3] - area.bounds[1])
        pitch, w, y = 3.4, 0.4, GROUND_Y + LIFT["Row"] + CROP_HEIGHT.get(crop, 0)
        ridge = CROP_HEIGHT.get(crop, 0) >= 1
        if ridge:
            w = pitch * 0.42
        row = "Field" + crop + "Row"
        for k in range(-int(reach / pitch), int(reach / pitch) + 1):
            ox, oz = cx - uz * k * pitch, cz + ux * k * pitch
            cut = area.intersection(shapely.LineString([(ox - ux * reach, oz - uz * reach), (ox + ux * reach, oz + uz * reach)]))
            for seg in getattr(cut, "geoms", [cut]):
                if seg.is_empty or seg.geom_type != "LineString":
                    continue
                (x1, z1), (x2, z2) = seg.coords[0], seg.coords[-1]
                if ridge:
                    top = y + ROW_RIDGE_M
                    for side in (-1, 1):
                        slope = [(x1 + side * uz * w, y, z1 - side * ux * w), (x1, top, z1),
                                 (x2, top, z2), (x2 + side * uz * w, y, z2 - side * ux * w)]
                        self.face(row, *(slope if side > 0 else slope[::-1]))  # both slopes face outward
                else:
                    self.face(row, (x1 - uz * w, y, z1 + ux * w), (x1 + uz * w, y, z1 - ux * w),
                              (x2 + uz * w, y, z2 - ux * w), (x2 - uz * w, y, z2 + ux * w))
                if crop == "Stubble" and k % 9 == 0:
                    for i in range(int(seg.length / 28)):
                        if self.rng.random() < 0.5:
                            t = (i + 0.5) / int(seg.length / 28)
                            self.bale(x1 + (x2 - x1) * t, z1 + (z2 - z1) * t)

    def bale(self, x, z):
        """A round bale lying on its side."""
        radius, width = 0.75, 1.2
        turn = self.rng.uniform(0, math.pi)
        ax, az = math.cos(turn) * width / 2, math.sin(turn) * width / 2
        px, pz = -math.sin(turn), math.cos(turn)
        rim = [(math.cos(i * math.tau / 6) * radius, math.sin(i * math.tau / 6) * radius) for i in range(6)]
        at = lambda e, d, end: (x + px * e + ax * end, GROUND_Y + radius + d, z + pz * e + az * end)
        for (e1, d1), (e2, d2) in zip(rim, rim[1:] + rim[:1]):
            self.face("Hay", at(e1, d1, -1), at(e2, d2, -1), at(e2, d2, 1), at(e1, d1, 1))
        for end in (-1, 1):
            self.face("Hay", *(at(e, d, end) for e, d in rim))

    def hedges(self, field):
        """Bushes scattered along long field margins near the farm."""
        ring = field["rings"][0]
        for (x1, z1), (x2, z2) in zip(ring, ring[1:] + ring[:1]):
            span = math.dist((x1, z1), (x2, z2))
            if span < 80 or math.hypot((x1 + x2) / 2, (z1 + z2) / 2) > DETAIL_M:
                continue
            for _ in range(int(span / 25)):
                t = self.rng.random()
                x, z = x1 + (x2 - x1) * t, z1 + (z2 - z1) * t
                if self.rng.random() < 0.3 and not self.keep_out.contains(shapely.Point(x, z)):
                    # Hedge bushes share the deep green of oak and ash crowns.
                    self.tree(x, z, self.rng.uniform(1.6, 3.2), self.rng.uniform(1.0, 1.8), "CanopyDeep", bush=True)

    def tree(self, x, z, height, radius, crown, bush=False):
        """A rounded crown of two rings over a shallow underside cone.

        Near the farm the underside is a darker material, for the shade inside a real crown, and a tree stands on a
        three-sided trunk; closer still, two smaller lobes bulge out of the crown. Farther away, where none of that can
        be made out, the crown is one mesh that shares its rings and reaches down to the ground.
        """
        turn = (x * 7.3 + z * 3.1) % math.tau
        distance = math.hypot(x, z)
        near = distance < DETAIL_M
        trunk = near and not bush
        base = GROUND_Y + height * 0.3 if trunk else GROUND_Y
        self.crown(x, z, base, GROUND_Y + height * 0.52, height * 0.48, radius, crown, turn, near)
        if trunk and distance < LOBED_M:
            for k in (0, 1):
                a = turn + k * 2.4 + 0.6
                lobe_x, lobe_z = x + radius * 0.55 * math.cos(a), z + radius * 0.55 * math.sin(a)
                lobe_y = GROUND_Y + height * (0.5 + 0.12 * k)
                self.crown(lobe_x, lobe_z, lobe_y - height * 0.06, lobe_y, height * 0.26, radius * 0.55, crown,
                           turn + 1.1 * (k + 1), near)
        if not trunk:
            return
        vertices, faces = self.groups["CanopyTrunk"]
        start, w = len(vertices), min(0.18 + height * 0.02, 0.45)
        for i in range(3):
            t = turn + i * math.tau / 3
            vertices += [(round(x + w * math.cos(t), 2), GROUND_Y, round(z + w * math.sin(t), 2)),
                         (round(x + w * math.cos(t), 2), round(base + 0.3, 1), round(z + w * math.sin(t), 2))]
        faces.extend([[start + 2 * i, start + 2 * i + 1, start + (2 * i + 3) % 6, start + (2 * i + 2) % 6]
                      for i in range(3)])

    def crown(self, x, z, base, belly, rise, radius, crown, turn, near):
        """One crown dome: its widest ring at `belly`, rising `rise` to the apex, over a cone down to `base`.

        Each rim vertex is pushed in or out a little, so neighbouring crowns do not share one silhouette.
        """
        n = 6 if near else 5
        jitter = [self.rng.uniform(0.82, 1.12) for _ in range(2 * n)]

        def ring(y, r, offset, scale):
            return [(round(x + r * s * math.cos(turn + (i + offset) * math.tau / n), 1), round(y, 1),
                     round(z + r * s * math.sin(turn + (i + offset) * math.tau / n), 1)) for i, s in enumerate(scale)]

        # Upper crown: widest ring, a narrower shoulder ring turned half a step, then the apex.
        belly_points = ring(belly, radius, 0, jitter[:n])
        vertices, faces = self.groups[crown]
        start = len(vertices)
        vertices.extend(belly_points + ring(belly + rise * 0.58, radius * 0.72, 0.5, jitter[n:])
                        + [(x, round(belly + rise, 1), z)])
        for i in range(n):
            a, b, c, d = start + i, start + (i + 1) % n, start + n + i, start + n + (i + 1) % n
            faces.extend([[a, c, b], [b, c, d], [c, start + 2 * n, d]])
        # Underside: a shallow cone from the crown base out to the widest ring.
        belly_ring = start
        if near:
            vertices, faces = self.groups["CanopyUnder"]
            belly_ring = len(vertices)
            vertices.extend(belly_points)
        pole = len(vertices)
        vertices.append((x, round(base, 1), z))
        faces.extend([[pole, belly_ring + i, belly_ring + (i + 1) % n] for i in range(n)])

    def building(self, building, old, wall="Wall", tile="Roof"):
        """Walls on the mapped footprint; a gabled roof over its oriented box, or a flat one."""
        eave = GROUND_Y + building["height_m"]
        for ring in building["rings"][:1]:
            for (x1, z1), (x2, z2) in zip(ring, ring[1:] + ring[:1]):
                self.face(wall, (x1, GROUND_Y, z1), (x2, GROUND_Y, z2), (x2, eave, z2), (x1, eave, z1))
        if building["gable"] is None:
            self.fill("RoofFlat", building["rings"], eave)
            return
        c = building["gable"]
        if math.dist(c[0], c[1]) < math.dist(c[1], c[2]):
            c = c[1:] + c[:1]  # c0-c1 is a long side
        span = math.dist(c[1], c[2])
        ridge = eave + min(span * .37, 4.0)
        r0 = ((c[0][0] + c[3][0]) / 2, ridge, (c[0][1] + c[3][1]) / 2)
        r1 = ((c[1][0] + c[2][0]) / 2, ridge, (c[1][1] + c[2][1]) / 2)
        p = [(x, eave, z) for x, z in c]
        roof = "RoofOld" if old else tile
        if self.mapped_yard and building.get("osm_way") in {1550518395, 1550518396, 1550518401, 1550518402}:
            roof = "RoofFlat"
        self.face(roof, p[0], p[1], r1, r0)
        self.face(roof, p[2], p[3], r0, r1)
        self.face(wall, p[1], p[2], r1)
        self.face(wall, p[3], p[0], r0)

    def build(self):
        h = self.data["half_size_m"]
        tones = self.field_tones()
        for crop, gain in self.crop_gain.items():
            for part in ("Row", "Edge"):
                if "Field" + crop + part in self.colours:
                    name = "Field" + crop + part
                    self.colours[name] = tuple(round(c * gain, 4) for c in self.colours[name])
        # Headland grass is drawn as dry August meadow, at the meadows' measured brightness. Near the farm, where it
        # is seen up close, the shader draws it on the open ground only, so no pixel there is shaded twice. Farther
        # away one flat sheet lies under all the fields: the open ground there is thousands of thin headlands, too
        # many vertices to cut out, and a flat colour costs little to draw twice.
        meadow = self.crop_gain.get("Meadow", 1.0) * luminance(CROPS["Meadow"][0])
        grass = tuple(round(c * meadow / luminance(COLOURS["Grass"]), 4) for c in COLOURS["Grass"])
        self.colours["Grass"] = self.colours["GrassFar"] = grass
        self.shaded["Grass"] = ("field_crop", "Grass")
        covered = [shapely.Polygon(item["rings"][0], item["rings"][1:])
                   for key in ("fields", "cover", "water") for item in self.data[key]]
        y, p = GROUND_Y + LIFT["Grass"], PHOTO_M
        # Grown half a metre under the fields, then simplified by less than that, so no gap opens at their edges.
        near_open = shapely.box(-p, -p, p, p).difference(shapely.union_all(covered))
        near_open = near_open.buffer(0.5, join_style="mitre").simplify(0.2).intersection(shapely.box(-p, -p, p, p))
        for part in self.unfarmed(near_open):
            self.fill("Grass", part, y)
        self.fill("GrassFar", [[(-h, -h), (-h, h), (h, h), (h, -h)], [(-p, -p), (p, -p), (p, p), (-p, p)]], y)
        for field, (crop, tone) in zip(self.data["fields"], tones):
            top = GROUND_Y + CROP_HEIGHT.get(crop, 0)
            material = self.ground("Field" + crop, field["rings"], tone)
            for part in self.unfarmed(shapely.Polygon(field["rings"][0], field["rings"][1:])):
                self.fill(material, part, top)
            self.crop_edge(field, crop)
            self.field_detail(field, crop)
            self.hedges(field)
        for cover in self.data["cover"]:
            name = "Cover" + cover["kind"].capitalize()
            self.fill(self.ground(name, cover["rings"]), cover["rings"], GROUND_Y + LIFT.get(name, 0))
        for water in self.data["water"]:
            self.fill("Water", water["rings"], GROUND_Y + LIFT["Water"])
        for road in self.data["roads"]:
            name = "Road" + road["kind"].capitalize()
            self.fill(name, road["rings"], GROUND_Y + LIFT[name])
        crowns = list(CROWNS)
        for i, (x, z, height, radius) in enumerate(self.data["trees"]):
            if self.mapped_yard and cenej.near_yard(x, z):
                continue  # The yard draws a trunk and leaf cards here instead.
            self.tree(x, z, height, radius, crowns[i * 7 % len(crowns)])
        if self.mapped_yard:
            for i, (x, z, height, radius) in enumerate(cenej.spring_trees()):
                self.tree(x, z, height, radius, crowns[i * 7 % len(crowns)])
        walls, roofs = list(WALL_TINTS), list(ROOF_TINTS)
        for i, building in enumerate(self.data["buildings"]):
            if self.mapped_yard and building.get("osm_way") in cenej.DETAILED:
                continue
            self.building(building, i % 4 == 0, walls[i * 7 % len(walls)], roofs[i * 5 % len(roofs)])
        return self.groups
