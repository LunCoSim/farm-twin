# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "rasterio", "shapely"]
# ///
"""Derive the low-poly surroundings from OpenStreetMap and the pinned Sentinel-2 scene.

OpenStreetMap (data/earth/osm_surroundings.json, ODbL) supplies what is mapped: roads and field tracks, canals,
woods, orchards, farmyards, the village and building footprints. The tracks, roads and canals divide the farmland
into blocks; Sentinel-2 L2A reflectance (B04, B03, B02, B08) then cuts each block into strip fields where the crop
changes across it and colours every field with its measured mean.

Writes data/earth/surroundings.json in the Twin's local frame (+X grid east, +Z grid south, metres).
"""

import argparse
import json
from pathlib import Path

import datasets
import numpy as np
import rasterio
import shapely
from rasterio import features
from rasterio.transform import Affine
from rasterio.warp import transform as reproject, transform_bounds

from farm_scene import FieldFrame

ROOT = Path(__file__).resolve().parents[1]
OSM_FILE = "data/earth/osm_surroundings.json"
OVERPASS = "https://overpass-api.de/api/interpreter"
BANDS = {"red": "B04", "green": "B03", "blue": "B02", "nir": "B08"}
# OSM highway classes drawn as roads, and their widths in metres.
HIGHWAY = {"track": "track", "service": "street", "residential": "street", "unclassified": "street",
           "living_street": "street", "tertiary": "main", "secondary": "main", "primary": "main"}
ROAD_WIDTH = {"track": 3.5, "street": 6.0, "main": 7.5}
WATER_WIDTH = {"canal": 6.0, "river": 8.0, "stream": 3.0, "ditch": 2.5, "drain": 2.5}
COVER = {("landuse", "forest"): "forest", ("natural", "wood"): "forest", ("natural", "scrub"): "forest",
         ("landuse", "orchard"): "orchard", ("landuse", "vineyard"): "orchard",
         ("landuse", "farmyard"): "farmyard", ("landuse", "residential"): "residential",
         ("landuse", "industrial"): "industrial", ("landuse", "meadow"): "grass", ("landuse", "grass"): "grass",
         ("natural", "grassland"): "grass", ("leisure", "pitch"): "grass"}
STRIP_STEP_M = 10  # profile bin across a block: one Sentinel-2 pixel
MIN_STRIP_M = 20
STRIP_EDGE = 0.16  # feature change between neighbouring bins that starts a new field
FARM_MARGIN_M = 60  # the authored farm lane, yard and trees east of the field ring
SEAM_M = 1.0  # inset of each field, leaving a visible seam to its neighbours


def kmeans(x, k, weights, rounds=30, seed=1):
    rng = np.random.default_rng(seed)
    centres = x[rng.choice(len(x), min(k, len(x)), replace=False)]
    for _ in range(rounds):
        label = ((x[:, None] - centres[None]) ** 2).sum(-1).argmin(1)
        centres = np.array([np.average(x[label == i], axis=0, weights=weights[label == i]) if (label == i).any()
                            else centres[i] for i in range(len(centres))])
    return label, centres


def fetch_bands(pack, half_m):
    item = datasets.item_record(pack["scene_id"])
    ox, oy = pack["origin_projected_m"]
    step = pack["resolution_m"]
    # Whole source pixels, plus one: a fractional window would shift the ground.
    west, north = ((ox - half_m) // step) * step, -((-(oy + half_m)) // step) * step
    side = round(2 * half_m / step) + 1
    bounds = (west, north - side * step, west + side * step, north)
    epsg = item["properties"]["proj:epsg"]
    if f"EPSG:{epsg}" != pack["crs"]:
        raise ValueError(f"The scene is in EPSG:{epsg}, the Earth pack is in {pack['crs']}")
    path = datasets.pixels(datasets.pixel_item(item, config_bbox()), list(BANDS.values()), bounds, epsg,
                           (side, side), "surroundings")
    with rasterio.open(path) as src:
        bands = {name: datasets.reflectance(src.read(number).astype(np.float64),
                                            item["properties"].get("s2:processing_baseline"))
                 for number, name in enumerate(BANDS, 1)}
    if (np.stack(list(bands.values())) <= 0).all(axis=0).mean() > 0.01:
        raise ValueError("More than 1% of the surroundings has no data in the pinned scene")
    return bands, (west - ox, oy - north)  # local X east, Z south of the window's north-west corner


def config_bbox():
    return json.loads((ROOT / "data/field/demo.json").read_text(encoding="utf-8"))["bbox_wgs84"]


def fetch_osm(pack, half_m):
    ox, oy = pack["origin_projected_m"]
    west, south, east, north = transform_bounds(pack["crs"], "EPSG:4326", ox - half_m, oy - half_m, ox + half_m, oy + half_m)
    box = f"{south:.5f},{west:.5f},{north:.5f},{east:.5f}"
    kinds = ("way[landuse]", "relation[landuse]", "way[natural]", "relation[natural]", "way[building]",
             "way[highway]", "way[waterway]", "way[leisure]")
    query = f"[out:json][timeout:90];({''.join(f'{k}({box});' for k in kinds)});out geom;"
    address = datasets.url(OVERPASS, {"data": query})
    key = f"osm_{datasets.short(address)}"
    found = datasets.fetch(key, address, "OpenStreetMap surroundings (ODbL)", f"osm/{key}.json", again=True)
    (ROOT / OSM_FILE).write_bytes(found.read_bytes())


def osm_features(pack, half_m):
    osm = json.loads((ROOT / OSM_FILE).read_text(encoding="utf-8"))
    ox, oy = pack["origin_projected_m"]
    square = shapely.box(-half_m, -half_m, half_m, half_m)

    def local(points):
        xs, ys = reproject("EPSG:4326", pack["crs"], [p["lon"] for p in points], [p["lat"] for p in points])
        return [(x - ox, oy - y) for x, y in zip(xs, ys)]

    def area(element):
        if element["type"] == "way":
            ring = local(element["geometry"])
            return shapely.make_valid(shapely.Polygon(ring)) if len(ring) >= 4 and ring[0] == ring[-1] else None
        outer = [shapely.LineString(local(m["geometry"])) for m in element.get("members", [])
                 if m.get("role") == "outer" and len(m.get("geometry", [])) >= 2]
        inner = [shapely.LineString(local(m["geometry"])) for m in element.get("members", [])
                 if m.get("role") == "inner" and len(m.get("geometry", [])) >= 2]
        shell = shapely.union_all(list(shapely.polygonize(outer).geoms)) if outer else None
        if shell is not None and inner:
            shell = shell.difference(shapely.union_all(list(shapely.polygonize(inner).geoms)))
        return shell

    roads, water, covers, buildings = {k: [] for k in ROAD_WIDTH}, [], [], []
    for element in osm["elements"]:
        tags = element.get("tags", {})
        if "highway" in tags and element["type"] == "way":
            kind = HIGHWAY.get(tags["highway"])
            if kind:
                roads[kind].append(shapely.LineString(local(element["geometry"])))
        elif "waterway" in tags and element["type"] == "way":
            width = WATER_WIDTH.get(tags["waterway"])
            if width:
                water.append(shapely.LineString(local(element["geometry"])).buffer(width / 2, cap_style="flat"))
        elif "building" in tags and element["type"] == "way":
            footprint = area(element)
            if footprint is not None and not footprint.is_empty:
                buildings.append((footprint, tags["building"], element["id"]))
        else:
            kind = next((COVER[(k, tags[k])] for k in ("landuse", "natural", "leisure") if (k, tags.get(k)) in COVER), None)
            shape = area(element) if kind else None
            shape = shape.intersection(square) if shape is not None else None
            if shape is not None and not shape.is_empty:
                covers.append((kind, shape))
    return square, roads, water, covers, buildings, osm["osm3s"]["timestamp_osm_base"]


def field_strips(part, feature, colour, transform, shape):
    """Cut one block across its rows where Sentinel-2 shows the crop changing."""
    mask = features.rasterize([(part, 1)], out_shape=shape, transform=transform, dtype="uint8").astype(bool)
    rows, cols = np.nonzero(mask)
    if len(rows) < 12:
        return []
    corners = list(part.minimum_rotated_rectangle.exterior.coords)
    edges = [np.subtract(corners[i + 1], corners[i]) for i in range(2)]
    along = max(edges, key=np.linalg.norm)
    along = along / np.linalg.norm(along)
    x, z = transform * (cols + 0.5, rows + 0.5)
    best = None
    for axis in (along, np.array([-along[1], along[0]])):
        position = x * axis[0] + z * axis[1]
        low = position.min()
        bins = ((position - low) // STRIP_STEP_M).astype(int)
        count = np.bincount(bins)
        profile = np.stack([np.bincount(bins, f[rows, cols], len(count)) for f in feature]) / np.maximum(count, 1)
        change = np.linalg.norm(np.diff(profile, axis=1), axis=0) * ((count[:-1] > 1) & (count[1:] > 1))
        score = change.mean() if len(change) else 0.0
        if best is None or score > best[0]:
            best = (score, axis, low, bins, change, count)
    _, axis, low, bins, change, count = best
    cuts, last, gap = [], 0, MIN_STRIP_M // STRIP_STEP_M
    for i in np.argsort(-change):
        if change[i] < STRIP_EDGE:
            break
        edge = i + 1
        if edge >= gap and len(count) - edge >= gap and all(abs(edge - c) >= gap for c in cuts):
            cuts.append(edge)
    bounds = [0, *sorted(cuts), len(count)]
    normal = np.array([-axis[1], axis[0]])
    pixel_colour = np.stack([c[rows, cols] for c in colour], -1)
    strips = []
    for start, end in zip(bounds, bounds[1:]):
        a, b, reach = low + start * STRIP_STEP_M, low + end * STRIP_STEP_M, 1e4
        if start == 0:
            a -= STRIP_STEP_M
        if end == len(count):
            b += STRIP_STEP_M
        slab = shapely.Polygon([tuple(axis * a + normal * -reach), tuple(axis * b + normal * -reach),
                                tuple(axis * b + normal * reach), tuple(axis * a + normal * reach)])
        strip = part.intersection(slab)
        inside = (bins >= start) & (bins < end)
        if strip.is_empty or not inside.any():
            continue
        strips.append((strip, pixel_colour[inside].mean(0)))
    return strips


def build(pack, bands, origin, half_m, colours, seed):
    resolution = pack["resolution_m"]
    transform = Affine(resolution, 0, origin[0], 0, resolution, origin[1])  # row 0 is grid north (-Z)
    r, g, b, n = (bands[k] for k in BANDS)
    ndvi = (n - r) / np.maximum(n + r, 1e-4)
    feature = [np.log(r + .01), np.log(g + .01), np.log(b + .01), ndvi]
    # Only the fallback layout needs space for the illustrative yard east of the field.
    keep_out = shapely.Polygon(pack["field_ring_local_xz_m"]).buffer(SEAM_M, join_style="mitre")
    if pack["field_id"] != "cenej-demo":
        frame = FieldFrame(pack["field_ring_local_xz_m"])
        mid, edge = (frame.east + frame.west) / 2, frame.east + FARM_MARGIN_M
        band = [(mid, frame.north), (edge, frame.north), (edge, frame.south + 2), (mid, frame.south + 2)]
        keep_out = keep_out.union(shapely.Polygon([frame.point(x, 0, z)[::2] for x, z in band]))
    square, road_lines, water, covers, buildings, timestamp = osm_features(pack, half_m)

    # Roads by class; a higher class wins where they cross.
    roads, taken = {}, shapely.Polygon()
    for kind in ("main", "street", "track"):
        shape = shapely.union_all([line.buffer(ROAD_WIDTH[kind] / 2, cap_style="flat") for line in road_lines[kind]])
        roads[kind] = shape.intersection(square).difference(taken)
        taken = taken.union(shape)
    water_shape = shapely.union_all(water).intersection(square).difference(taken) if water else shapely.Polygon()

    # Field blocks lie between roads, tracks and canals, outside mapped non-field cover.
    dividers = [*road_lines["main"], *road_lines["street"], *road_lines["track"],
                *(shapely.LineString(w.exterior.coords) for w in water), square.exterior]
    network = shapely.union_all(dividers).intersection(square.buffer(1))
    blocks = list(shapely.polygonize(list(getattr(network, "geoms", [network]))).geoms)
    not_field = shapely.union_all([shape for _, shape in covers] + [taken, shapely.union_all(water) if water else shapely.Polygon()])
    fields = []
    for block in blocks:
        land = block.difference(not_field)
        for part in getattr(land, "geoms", [land]):
            if part.geom_type == "Polygon" and part.area > 400:
                fields += field_strips(part, feature, (r, g, b), transform, r.shape) or [(part, None)]
    known = np.array([c for _, c in fields if c is not None])
    areas = np.array([s.area for s, c in fields if c is not None]) + 1
    _, palette = kmeans(known, colours, areas)
    mean_ndvi = lambda shape: float(ndvi[features.rasterize([(shape, 1)], out_shape=r.shape, transform=transform,
                                                            dtype="uint8").astype(bool)].mean() if shape.area > 150 else 0)
    field_out = []
    for shape, colour in fields:
        if colour is None:
            continue
        inset = shape.buffer(-SEAM_M / 2, join_style="mitre")
        index = int(((palette - colour) ** 2).sum(-1).argmin())
        crop = mean_ndvi(inset) > 0.62
        for part in getattr(inset, "geoms", [inset]):
            if part.geom_type == "Polygon" and part.area > 100:
                field_out.append({"colour": index, "crop": crop, "rings": rings(part)})

    cover_out = []
    for kind, shape in covers:
        shape = shape.difference(taken).buffer(-0.5, join_style="mitre")
        for part in getattr(shape, "geoms", [shape]):
            if part.geom_type == "Polygon" and part.area > 50:
                cover_out.append({"kind": kind, "rings": rings(part)})

    rng = np.random.default_rng(seed)
    building_out = []
    for footprint, use, way in buildings:
        footprint = footprint.intersection(square)
        if footprint.is_empty or footprint.intersects(keep_out) or footprint.geom_type != "Polygon" or footprint.area < 8:
            continue
        large = use in ("farm_auxiliary", "barn", "industrial", "warehouse", "agricultural", "commercial", "church")
        box = footprint.minimum_rotated_rectangle
        building_out.append({
            "osm_way": way,
            "rings": rings(footprint.simplify(0.3)),
            "height_m": round(float(rng.uniform(5.0, 7.0) if large else rng.uniform(3.2, 4.4)), 1),
            "gable": [[round(x, 1), round(z, 1)] for x, z in box.exterior.coords[:4]]
            if footprint.area / box.area > 0.75 else None,
        })

    # Trees: dense-canopy Sentinel-2 pixels, plus planted woods and orchards from OSM.
    luminance = 0.2126 * r + 0.7152 * g + 0.0722 * b
    blocked = shapely.union_all([taken, keep_out, *(f for f, _, _ in buildings)])
    trees = []
    for row, col in zip(*np.nonzero((ndvi > 0.6) & (luminance < 0.06))):
        x, z = transform * (col + 0.5 + rng.uniform(-.4, .4), row + 0.5 + rng.uniform(-.4, .4))
        if rng.random() < 0.3:
            trees.append((x, z, rng.uniform(8, 15), rng.uniform(2.6, 4.2)))
    for kind, shape in covers:
        if kind not in ("forest", "orchard"):
            continue
        step = 12.0 if kind == "forest" else 9.0
        x0, z0, x1, z1 = shape.bounds
        for x in np.arange(x0, x1, step):
            for z in np.arange(z0, z1, step):
                px, pz = x + rng.uniform(-1.5, 1.5), z + rng.uniform(-1.5, 1.5)
                if shapely.contains_xy(shape, px, pz):
                    trees.append((px, pz, *((rng.uniform(9, 16), rng.uniform(2.8, 4.2)) if kind == "forest"
                                            else (rng.uniform(4, 6), rng.uniform(1.8, 2.4)))))
    trees = [t for t in trees if shapely.Point(t[0], t[1]).within(square) and not shapely.contains_xy(blocked, t[0], t[1])]

    return {
        "scene_id": pack["scene_id"], "bands": list(BANDS.values()), "half_size_m": half_m, "frame": pack["axes"],
        "osm": {"file": OSM_FILE, "timestamp": timestamp, "licence": "ODbL, (c) OpenStreetMap contributors"},
        "palette": [[round(float(c), 4) for c in colour] for colour in palette],
        "canopy": [round(float(c[(ndvi > 0.6) & (luminance < 0.06)].mean()), 4) for c in (r, g, b)],
        "keep_out": [[round(x, 1), round(z, 1)] for x, z in keep_out.exterior.coords[:-1]],
        "fields": field_out, "cover": cover_out,
        "roads": [{"kind": kind, "rings": rings(part)} for kind, shape in roads.items()
                  for part in getattr(shape, "geoms", [shape]) if part.geom_type == "Polygon" and part.area > 5],
        "water": [{"rings": rings(part)} for part in getattr(water_shape, "geoms", [water_shape])
                  if part.geom_type == "Polygon" and part.area > 5],
        "buildings": building_out,
        "trees": [[round(x, 1), round(z, 1), round(h, 1), round(w, 1)] for x, z, h, w in trees],
    }


def rings(polygon):
    """Rings of a polygon on the 0.1 m grid. Snapping keeps it valid; the caller passes a single Polygon."""
    snapped = shapely.set_precision(polygon, 0.1)
    snapped = max(getattr(snapped, "geoms", [snapped]), key=lambda p: p.area if p.geom_type == "Polygon" else 0)
    return [[[round(x, 1), round(z, 1)] for x, z in ring.coords[:-1]] for ring in (snapped.exterior, *snapped.interiors)]


def bake(half_m, colours, refresh_osm):
    path = ROOT / "data/earth/sources.json"
    pack = json.loads(path.read_text(encoding="utf-8"))
    if refresh_osm or not (ROOT / OSM_FILE).is_file():
        fetch_osm(pack, half_m)
    bands, origin = fetch_bands(pack, half_m)
    data = build(pack, bands, origin, half_m, colours, seed=7)
    out = ROOT / "data/earth/surroundings.json"
    out.write_text(json.dumps(data, separators=(",", ":")) + "\n", encoding="utf-8")
    pack["surroundings"] = {
        "file": "data/earth/surroundings.json",
        "bands": list(BANDS.values()),
        "osm": OSM_FILE,
        "half_size_m": half_m,
        "source_resolution_m": pack["resolution_m"],
        **{key: len(data[key]) for key in ("fields", "cover", "roads", "buildings", "trees")},
    }
    path.write_text(json.dumps(pack, indent=2) + "\n", encoding="utf-8")
    print(f"Saved {out}: " + ", ".join(f"{len(data[k])} {k}" for k in ("fields", "cover", "roads", "water", "buildings", "trees")))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--half-size", type=float, default=3000, help="Half width of the square around the origin, metres")
    parser.add_argument("--colours", type=int, default=40, help="Field palette size")
    parser.add_argument("--refresh-osm", action="store_true", help=f"Download {OSM_FILE} again from the Overpass API")
    args = parser.parse_args()
    bake(args.half_size, args.colours, args.refresh_osm)
