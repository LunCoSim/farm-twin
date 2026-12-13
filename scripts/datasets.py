"""Get source data through LunCoSim's dataset downloader.

The preparation scripts never download anything themselves. Each source is a
dataset in the Twin's Assets.toml: a new one is declared there, then
`lunco-assets download` fetches it into the Twin's .cache folder. Set
LUNCO_ASSETS to the tool if it is not on PATH.
"""

import hashlib
import json
import os
import subprocess
import tomllib
from pathlib import Path
from urllib.parse import urlencode

ROOT = Path(__file__).resolve().parents[1]
TOOL = os.environ.get("LUNCO_ASSETS", "lunco-assets")
PLANETARY = "https://planetarycomputer.microsoft.com/api"
EARTH_SEARCH = "https://earth-search.aws.element84.com/v1"


class DownloadFailed(RuntimeError):
    """LunCoSim could not deliver a dataset."""


def url(base, params):
    return f"{base}?{urlencode(params, doseq=True, safe=':,/()')}"


def fetch(key, address, name, filename, again=False):
    """The local file of one dataset, declaring and downloading it as needed.

    `again` drops the cached copy first, for a source that has changed since.
    """
    manifest = ROOT / "Assets.toml"
    text = manifest.read_text(encoding="utf-8")
    declared = tomllib.loads(text).get(key)
    if declared is None:
        dest = f"sources/{filename}"
        block = f'\n[{key}]\nname = {json.dumps(name)}\nurl = {json.dumps(address)}\ndest = "{dest}"\n'
        manifest.write_text(text.rstrip("\n") + "\n" + block, encoding="utf-8")
    elif declared["url"] != address:
        raise DownloadFailed(f"Assets.toml [{key}] has another address; remove that entry to declare it again")
    else:
        dest = declared["dest"]
    path = ROOT / ".cache" / dest
    if again:
        path.unlink(missing_ok=True)
    if not path.is_file():
        try:
            subprocess.run([TOOL, "download", "--twin", str(ROOT), "-a", key], check=True)
        except (OSError, subprocess.CalledProcessError) as error:
            raise DownloadFailed(f"LunCoSim could not download {key}: {error}") from error
    if not path.is_file():
        raise DownloadFailed(f"LunCoSim did not deliver {key} to {path}")
    return path


def short(value):
    return hashlib.sha256(value.encode()).hexdigest()[:8]


def crop_url(item, assets, bounds, epsg, size):
    """A small GeoTIFF holding only the requested ground, one band per asset."""
    west, south, east, north = (int(v) for v in bounds)
    return url(f"{PLANETARY}/data/v1/item/bbox/{west},{south},{east},{north}/{size[0]}x{size[1]}.tif",
               {"collection": "sentinel-2-l2a", "item": item, "assets": assets,
                "coord_crs": f"epsg:{epsg}", "dst_crs": f"epsg:{epsg}"})


def pixel_item(record, bounds_wgs84):
    """Planetary Computer's name for an Earth Search acquisition: same day and tile."""
    day = record["properties"]["datetime"][:10]
    tile = "_T" + record["id"].split("_")[1] + "_"
    address = url(f"{PLANETARY}/stac/v1/search", {
        "collections": "sentinel-2-l2a", "bbox": ",".join(map(str, bounds_wgs84)),
        "datetime": f"{day}T00:00:00Z/{day}T23:59:59Z"})
    path = fetch(f"s2_search_{short(address)}", address, f"Sentinel-2 tiles on {day}",
                 f"s2/search-{day}-{short(address)}.json")
    found = sorted(f["id"] for f in json.loads(path.read_text(encoding="utf-8"))["features"] if tile in f["id"])
    if not found:
        raise DownloadFailed(f"No pixels published for {record['id']}")
    return found[-1]


def pixels(item, assets, bounds, epsg, size, label):
    """The requested ground of one acquisition as a local GeoTIFF."""
    address = crop_url(item, assets, bounds, epsg, size)
    return fetch(f"s2_pixels_{short(address)}", address, f"Sentinel-2 {label}, {item[:19]}",
                 f"s2/{item}-{short(address)}.tif")


def reflectance(digital_numbers, baseline):
    """Surface reflectance; processing baseline 04.00 added 1000 to the stored numbers."""
    offset = 1000 if baseline and baseline >= "04.00" else 0
    return (digital_numbers - offset).clip(0) * 0.0001


def item_record(item):
    """The STAC description of one Sentinel-2 acquisition."""
    path = fetch(f"s2_item_{short(item)}", f"{EARTH_SEARCH}/collections/sentinel-2-l2a/items/{item}",
                 f"Sentinel-2 description, {item}", f"s2/{item}.json")
    return json.loads(path.read_text(encoding="utf-8"))
