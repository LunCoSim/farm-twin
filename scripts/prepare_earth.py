# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "pillow", "pyproj", "rasterio", "shapely"]
# ///
"""Prepare an offline Earth pack from a pinned public Sentinel-2 STAC item."""

import argparse
import json
from itertools import islice
from pathlib import Path

import datasets
import numpy as np
import rasterio
from farm_input import field_config
from PIL import Image
from probes import probe_map, probe_path
from pyproj import Transformer
from rasterio.features import geometry_mask
from rasterio.transform import from_origin
from rasterio.warp import transform_bounds
from shapely.geometry import box, shape

ROOT = Path(__file__).resolve().parents[1]
STAC = "https://earth-search.aws.element84.com/v1/collections/sentinel-2-l2a/items/"
SEARCH = "https://earth-search.aws.element84.com/v1/search"
BANDS = (("red", "B04"), ("nir", "B08"), ("scl", "SCL"), ("green", "B03"), ("blue", "B02"))
SOIL = "https://maps.isric.org/mapserv"
CLOUD_AND_NODATA = [0, 1, 3, 7, 8, 9, 10, 11]


class InsufficientImagery(ValueError):
    """The acquisition cannot provide enough usable data for this parcel."""


def scene_candidates(bounds):
    address = datasets.url(SEARCH, {
        "collections": "sentinel-2-l2a", "bbox": ",".join(map(str, bounds)), "limit": 30,
        "query": json.dumps({"eo:cloud_cover": {"lt": 35}}), "sortby": "-properties.datetime"})
    key = f"s2_latest_{datasets.short(address)}"
    found = datasets.fetch(key, address, "Sentinel-2 acquisitions over the field", f"s2/{key}.json")
    crop = box(*bounds)
    for item in json.loads(found.read_text(encoding="utf-8"))["features"]:
        if item.get("geometry") and shape(item["geometry"]).covers(crop):
            yield item["id"]


def soil_url(lon, lat, part, metric):
    return datasets.url(SOIL, {
        "map": f"/map/{part}.map", "SERVICE": "WCS", "VERSION": "1.0.0", "REQUEST": "GetCoverage",
        "CRS": "EPSG:4326", "FORMAT": "GEOTIFF_INT16", "WIDTH": 3, "HEIGHT": 3,
        "BBOX": f"{lon-.002},{lat-.002},{lon+.002},{lat+.002}", "COVERAGE": f"{part}_0-5cm_{metric}"})


def soil_value(lon, lat, part, metric):
    """One SoilGrids value in percent, or None when the service has none."""
    address = soil_url(lon, lat, part, metric)
    key = f"soil_{part}_{datasets.short(address)}"
    try:
        path = datasets.fetch(key, address, f"SoilGrids {part} 0-5 cm, {metric}", f"soil/{key}.tif")
        with rasterio.open(path) as grid:
            value = next(grid.sample([(lon, lat)], masked=True))[0]
    except (datasets.DownloadFailed, rasterio.errors.RasterioError):
        return None
    return None if np.ma.is_masked(value) or not 0 <= value <= 1000 else float(value) / 10


def soil_context(lon, lat):
    """Query a small clipped grid and sample the modeled mean and interval."""
    results = {}
    for metric in ("mean", "Q0.05", "Q0.95"):
        value = soil_value(lon, lat, "clay", metric)
        if value is not None:
            results[metric] = value
    return {"source": "ISRIC SoilGrids", "source_url": "https://isric.org/explore/soilgrids/",
            "property": "clay", "depth_cm": [0, 5], "resolution_m": 250, "unit": "% by mass",
            "values": results, "status": "available" if "mean" in results else "unavailable",
            "note": "Modeled broad-area context; not a field sample or current moisture. Q0.05–Q0.95 is a prediction interval."}


def prepare(config, out):
    item = datasets.item_record(config["scene_id"])
    baseline = item["properties"].get("s2:processing_baseline")
    wgs = config["bbox_wgs84"]
    crs = f'EPSG:{item["properties"]["proj:epsg"]}'
    cell = 10
    west, south, east, north = transform_bounds("EPSG:4326", crs, *wgs)
    west, south = np.floor([west / cell, south / cell]) * cell
    east, north = np.ceil([east / cell, north / cell]) * cell
    width, height = round((east - west) / cell), round((north - south) / cell)
    if width * height > 250_000:
        raise ValueError("This map is too large for one prepared field. Select a single smaller parcel.")
    affine = from_origin(west, north, cell, cell)
    arrays = {}
    pixels = datasets.pixels(datasets.pixel_item(item, wgs), [asset for _, asset in BANDS],
                             (west, south, east, north), item["properties"]["proj:epsg"], (width, height), "field")
    with rasterio.open(pixels) as dataset:
        for number, (band, _) in enumerate(BANDS, 1):
            values = dataset.read(number).astype(np.float32)
            arrays[band] = values if band == "scl" else datasets.reflectance(values, baseline).astype(np.float32)
    total = arrays["nir"] + arrays["red"]
    valid = (np.isfinite(arrays["scl"]) & ~np.isin(arrays["scl"], CLOUD_AND_NODATA)
             & (arrays["red"] >= 0) & (arrays["nir"] >= 0) & (total > 0))
    ndvi = np.divide(arrays["nir"] - arrays["red"], total, out=np.zeros_like(total), where=valid)
    ndvi = np.clip(ndvi, -1, 1)
    stops = [-1, 0, 0.2, 0.4, 0.65, 0.85, 1]
    palette = np.array([[79, 87, 101], [145, 88, 58], [212, 159, 76], [210, 196, 92],
                        [125, 164, 85], [60, 122, 73], [25, 78, 59]])
    color = np.stack([np.interp(ndvi, stops, palette[:, n]) for n in range(3)], axis=-1).astype('uint8')
    rgb = np.stack([arrays[band] for band in ('red', 'green', 'blue')], axis=-1)
    rgb_valid = valid & np.isfinite(rgb).all(axis=-1)
    rgb = (255 * np.nan_to_num(np.clip(rgb / 0.3, 0, 1))**(1 / 1.8)).astype('uint8')
    color[~valid] = (65, 72, 82)
    rgb[~rgb_valid] = (65, 72, 82)

    to_grid = Transformer.from_crs("EPSG:4326", crs, always_xy=True)
    to_wgs = Transformer.from_crs(crs, "EPSG:4326", always_xy=True)
    origin_x, origin_y = (west + east) / 2, (south + north) / 2
    polygon = config.get("field_ring_wgs84") or [(wgs[0], wgs[1]), (wgs[2], wgs[1]),
                  (wgs[2], wgs[3]), (wgs[0], wgs[3]), (wgs[0], wgs[1])]
    stations = config["probes"]
    probe = stations[0]["wgs84"]
    grid_ring = [to_grid.transform(*p) for p in polygon]
    inside = geometry_mask([{"type": "Polygon", "coordinates": [grid_ring]}], (height, width), affine, invert=True)
    if not np.any(inside):
        raise ValueError("Field footprint contains no 10 m pixel centers")
    valid_fraction = float(valid[inside].mean())
    if valid_fraction < 0.8:
        raise InsufficientImagery(f"{item['id']} has only {valid_fraction:.0%} usable field pixels")
    local = lambda xy: [round(xy[0] - origin_x, 4), round(origin_y - xy[1], 4)]
    anchors = []
    for point in [grid_ring[0]] + [to_grid.transform(*p["wgs84"]) for p in stations]:
        lonlat = to_wgs.transform(*point)
        coords = local(to_grid.transform(*lonlat))
        if not np.allclose(coords, local(point), rtol=0, atol=0.001):
            raise ValueError("Coordinate round trip exceeded 1 mm")
        anchors.append({"lon_lat": lonlat, "local_xz_m": coords})
    out.mkdir(parents=True, exist_ok=True)
    for name, pixels in (("ndvi", color),):
        Image.fromarray(pixels).resize((width*8, height*8), Image.Resampling.NEAREST).save(out / f"{name}.png")
    field = {"type": "FeatureCollection", "features": [
        {"type": "Feature", "properties": {"field_id": config["field_id"], "source": config["description"]},
         "geometry": {"type": "Polygon", "coordinates": [polygon]}},
    ]}
    for p in stations:
        field["features"].append({"type": "Feature", "properties": {
            "probe_id": p["id"], "placement": p["placement"], "calibration": p["calibration"]},
            "geometry": {"type": "Point", "coordinates": p["wgs84"]}})
    (out.parent / "field" / "field.geojson").parent.mkdir(parents=True, exist_ok=True)
    (out.parent / "field" / "field.geojson").write_text(json.dumps(field, indent=2)+"\n", encoding="utf-8")
    projected_probe = to_grid.transform(*probe)
    col, row = map(int, np.floor(~affine * projected_probe))
    probe_ndvi = (round(float(ndvi[row, col]), 4)
                  if 0 <= row < height and 0 <= col < width and valid[row, col] else None)
    field_ndvi = ndvi[inside & valid]
    manifest = {"field_id": config["field_id"], "name": config["name"], "description": config["description"],
                "scene_id": item["id"], "acquired_at": item["properties"]["datetime"],
                "processing_baseline": baseline,
                "stac_item": STAC + item["id"], "resolution_m": cell, "valid_field_fraction": valid_fraction,
                "attribution": f'Contains modified Copernicus Sentinel data ({item["properties"]["datetime"][:4]})',
                "reflectance": {"pixels_from": "Microsoft Planetary Computer", "scale": 0.0001},
                "ndvi": {"bands": ["B08", "B04"], "formula": "(B08-B04)/(B08+B04)",
                         "masked_scl_classes": CLOUD_AND_NODATA, "color_stops": stops, "colors_rgb": palette.tolist(),
                         "field_min": round(float(field_ndvi.min()), 4), "field_max": round(float(field_ndvi.max()), 4),
                         "probe_pixel": probe_ndvi, "field_median": round(float(np.median(field_ndvi)), 4)},
                "crs": crs, "bounds_projected_m": [west, south, east, north], "origin_projected_m": [origin_x, origin_y],
                "axes": "+X grid east, +Y up, -Z grid north", "half_size_m": [width*cell/2, height*cell/2],
                "field_ring_local_xz_m": [local(p) for p in grid_ring], "alignment_checks": anchors,
                "probes": [{"id": p["id"], "prim_path": probe_path(i),
                            "local_xz_m": anchors[i]["local_xz_m"], "placement": p["placement"],
                            "calibration": p["calibration"]} for i, p in enumerate(stations, 1)],
                "soil": soil_context(*probe)}
    probe_map(manifest)
    manifest_path = out / "sources.json"
    if manifest_path.is_file():
        from soil_water import validate_profile
        try:
            previous = json.loads(manifest_path.read_text(encoding="utf-8"))
            cached = previous.get("soil_water") if isinstance(previous, dict) else None
            if cached:
                manifest["soil_water"] = validate_profile(cached, manifest)
        except (TypeError, ValueError):
            # A differently located or obsolete profile must never follow a new probe.
            pass
    manifest_path.write_text(json.dumps(manifest, indent=2)+"\n", encoding="utf-8")
    print(f"{item['id']} | {valid_fraction:.0%} valid field pixels | {width} x {height} cells")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    inputs = parser.add_mutually_exclusive_group()
    inputs.add_argument("--config", type=Path, help="Pinned Soil King config (defaults to the Čenej demo)")
    inputs.add_argument("--field", type=Path, help="One WGS84 GeoJSON polygon and optional probe point")
    parser.add_argument("--scene-id", help="Pin a Sentinel-2 item for --field. Omit to look up a suitable item.")
    parser.add_argument("--name", help="Display name for --field")
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    output = (args.output or ROOT / "data/earth").resolve()
    if args.field:
        if args.output is None:
            parser.error("Specify --output in your farm workspace when using --field")
        try:
            config = field_config(json.loads(args.field.read_text(encoding="utf-8-sig")), args.field.stem, args.name)
            candidates = [args.scene_id] if args.scene_id else islice(scene_candidates(config["bbox_wgs84"]), 6)
            for candidate in candidates:
                config["scene_id"] = candidate
                try:
                    prepare(config, output)
                    break
                except InsufficientImagery as error:
                    if args.scene_id:
                        raise
                    print(error)
            else:
                raise ValueError("No suitable single acquisition covered the field. Try an explicit --scene-id.")
        except (TypeError, ValueError, datasets.DownloadFailed) as error:
            parser.exit(1, f"Soil King field setup: {error}\n")
    else:
        if args.scene_id or args.name:
            parser.error("--scene-id and --name require --field")
        config_path = args.config or ROOT / "data/field/demo.json"
        prepare(json.loads(config_path.read_text(encoding="utf-8")), output)
