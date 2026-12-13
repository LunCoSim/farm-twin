# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "pillow", "pyproj", "rasterio", "shapely"]
# ///
"""Prepare the dates the Twin can load offline: Sentinel-2 NDVI, weather and soil texture.

A Twin script cannot download or process rasters, so this runs ahead of time. It writes
data/earth/dates/<date>/ndvi.png, data/earth/dates/index.json (provenance) and
scenarios/date_catalog.rhai (what the Twin reads).
"""

import argparse
import json
import shutil
import tempfile
from datetime import date, datetime, timedelta
from pathlib import Path

import datasets
import rasterio
from farm_input import field_context_key
from prepare_earth import SEARCH, InsufficientImagery, prepare, soil_value

ROOT = Path(__file__).resolve().parents[1]
WEATHER = "https://archive-api.open-meteo.com/v1/archive"
WEATHER_DAYS = 7


def candidates(bbox, start, end, max_cloud):
    """Acquisitions by month, least cloudy first."""
    address = datasets.url(SEARCH, {
        "collections": "sentinel-2-l2a", "bbox": ",".join(map(str, bbox)),
        "datetime": f"{start}T00:00:00Z/{end}T23:59:59Z",
        "query": json.dumps({"eo:cloud_cover": {"lt": max_cloud}}), "limit": 200})
    key = f"s2_season_{datasets.short(address)}"
    found = datasets.fetch(key, address, f"Sentinel-2 acquisitions, {start} to {end}", f"s2/{key}.json")
    months = {}
    for item in json.loads(found.read_text(encoding="utf-8"))["features"]:
        months.setdefault(item["properties"]["datetime"][:7], []).append(item)
    return {month: sorted(items, key=lambda i: i["properties"]["eo:cloud_cover"]) for month, items in months.items()}


def season_weather(lon, lat, start, end):
    """Modeled daily weather covering every acquisition week of the season."""
    address = datasets.url(WEATHER, {
        "latitude": lat, "longitude": lon, "timezone": "UTC",
        "start_date": (date.fromisoformat(start) - timedelta(days=WEATHER_DAYS - 1)).isoformat(), "end_date": end,
        "daily": "precipitation_sum,et0_fao_evapotranspiration,temperature_2m_max"})
    key = f"weather_season_{datasets.short(address)}"
    path = datasets.fetch(key, address, f"Open-Meteo daily weather, {start} to {end}", f"weather/{key}.json")
    return json.loads(path.read_text(encoding="utf-8"))["daily"]


def weather(daily, day):
    """Modeled weather over the week ending on the acquisition day (grid of several km, not a field gauge)."""
    last = daily["time"].index(day) + 1
    daily = {key: values[last - WEATHER_DAYS:last] for key, values in daily.items()}
    rain, et0, tmax = (daily[key] for key in
                       ("precipitation_sum", "et0_fao_evapotranspiration", "temperature_2m_max"))
    if len(rain) != WEATHER_DAYS or any(v is None for v in (*rain, *et0, tmax[-1])):
        return {"rain_7d_mm": -1, "et0_7d_mm": -1, "tmax_c": -99}
    return {"rain_7d_mm": round(sum(rain), 1), "et0_7d_mm": round(sum(et0), 1), "tmax_c": tmax[-1]}


def texture(lon, lat, part):
    """SoilGrids modeled mean for one texture fraction at 0-5 cm, in percent; -1 when unavailable."""
    value = soil_value(lon, lat, part, "mean")
    return -1 if value is None else value


def rhai(value):
    if isinstance(value, dict):
        return "#{" + ", ".join(f"{k}: {rhai(v)}" for k, v in value.items()) + "}"
    if isinstance(value, list):
        return "[\n" + "".join(f"        {rhai(v)},\n" for v in value) + "    ]"
    if isinstance(value, float):
        return repr(value)
    return json.dumps(value)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--config", type=Path, default=ROOT / "data/field/demo.json")
    parser.add_argument("--start", default="2026-03-01")
    parser.add_argument("--end", default="2026-12-12")
    parser.add_argument("--max-cloud", type=float, default=20)
    args = parser.parse_args()
    config = json.loads(args.config.read_text(encoding="utf-8"))
    bundled = json.loads((ROOT / "data/earth/sources.json").read_text(encoding="utf-8"))
    if config["field_id"] != bundled["field_id"]:
        parser.error("Use the config that produced this Twin's field and probe.")
    field_key = field_context_key(bundled)
    lon, lat = config["probes"][0]["wgs84"]
    months = candidates(config["bbox_wgs84"], args.start, args.end, args.max_cloud)
    # The bundled acquisition is always offered, so the default view is in the list.
    pinned = datasets.item_record(bundled["scene_id"])
    months[pinned["properties"]["datetime"][:7]] = [pinned]
    daily = season_weather(lon, lat, args.start, args.end)

    out = ROOT / "data/earth/dates"
    entries, provenance = [], []
    with tempfile.TemporaryDirectory() as scratch:
        prepared = Path(scratch) / "dates"
        for month in sorted(months):
            for item in months[month][:4]:
                stage = Path(scratch) / item["id"] / "earth"
                try:
                    prepare({**config, "scene_id": item["id"]}, stage)
                except (InsufficientImagery, rasterio.errors.RasterioError, datasets.DownloadFailed) as error:
                    print(error)
                    continue
                manifest = json.loads((stage / "sources.json").read_text(encoding="utf-8"))
                if field_context_key(manifest) != field_key:
                    parser.exit(1, "The prepared boundary or probe differs from the Twin's field.\n")
                day = manifest["acquired_at"][:10]
                (prepared / day).mkdir(parents=True, exist_ok=True)
                shutil.copy(stage / "ndvi.png", prepared / day / "ndvi.png")
                when = datetime.fromisoformat(manifest["acquired_at"])
                pixel = manifest["ndvi"]["probe_pixel"]
                values = weather(daily, day)
                entries.append({"day": int(day.replace("-", "")), "unix_s": int(when.timestamp()),
                                "image": f"data/earth/dates/{day}/ndvi.png",
                                "ndvi_pin": -2.0 if pixel is None else pixel,
                                "ndvi_field": manifest["ndvi"]["field_median"], **values})
                provenance.append({"date": day, "scene_id": item["id"], "acquired_at": manifest["acquired_at"],
                                   "stac_item": manifest["stac_item"], "attribution": manifest["attribution"],
                                   "valid_field_fraction": manifest["valid_field_fraction"],
                                   "ndvi": manifest["ndvi"], "weather": values})
                break
            else:
                print(f"{month}: no usable acquisition")
        default = next((i for i, entry in enumerate(provenance) if entry["scene_id"] == bundled["scene_id"]), None)
        if default is None:
            parser.exit(1, "The Twin's base acquisition could not be prepared.\n")
        soil = {part: texture(lon, lat, part) for part in ("clay", "sand", "silt")}
        shutil.copytree(prepared, out, dirs_exist_ok=True)

    (out / "index.json").write_text(json.dumps({
        "field_id": config["field_id"],
        "field_context_key": field_key,
        "base_scene_id": bundled["scene_id"],
        "weather": {"source": "Open-Meteo historical weather", "url": WEATHER, "licence": "CC BY 4.0",
                    "terms": "Free tier is for non-commercial use.", "window_days": WEATHER_DAYS},
        "soil_texture": {"source": "ISRIC SoilGrids", "licence": "CC BY 4.0", "depth_cm": [0, 5],
                         "resolution_m": 250, "percent": soil},
        "dates": provenance}, indent=2) + "\n", encoding="utf-8")
    (ROOT / "scenarios/date_catalog.rhai").write_text(
        "// Generated by scripts/prepare_dates.py. Sources and licences: data/earth/dates/index.json\n"
        f"fn dates() {{\n    {rhai(entries)}\n}}\n\n"
        f"fn default_index() {{ {default} }}\n\n"
        f"fn soil() {{ {rhai(soil)} }}\n", encoding="utf-8")
    print(f"{len(entries)} dates, default {entries[default]['day']}, soil {soil}")


if __name__ == "__main__":
    main()
