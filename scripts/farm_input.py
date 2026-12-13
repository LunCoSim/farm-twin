"""Normalize one grower boundary and optional probes from WGS84 GeoJSON."""

import hashlib
import json
import math
import re

from shapely.geometry import shape


def field_context_key(manifest):
    """Identify the field boundary and primary pin independently of the raster origin."""
    east, north = manifest["origin_projected_m"]

    def projected(xz):
        x, z = xz
        return [round(east + x, 3), round(north - z, 3)]

    context = {
        "field": manifest["field_id"],
        "crs": manifest["crs"],
        "boundary": [projected(xz) for xz in manifest["field_ring_local_xz_m"]],
        "pin": projected(manifest["alignment_checks"][1]["local_xz_m"]),
    }
    return hashlib.sha256(json.dumps(context, separators=(",", ":")).encode()).hexdigest()


def field_config(document, stem, name=None):
    if not isinstance(document, dict):
        raise TypeError("Use a GeoJSON geometry, Feature, or FeatureCollection")
    kind = document.get("type")
    if kind == "FeatureCollection":
        features = document.get("features", [])
    elif kind == "Feature":
        features = [document]
    else:
        features = [{"geometry": document}]

    boundaries, probes = [], []
    for feature in features:
        geometry_data = feature.get("geometry")
        if not isinstance(geometry_data, dict):
            raise TypeError("Each field feature needs a GeoJSON geometry")
        geometry = shape(geometry_data)
        props = feature.get("properties") or {}
        if geometry.geom_type == "Polygon":
            boundaries.append((geometry, props))
        elif geometry.geom_type == "Point":
            probes.append((geometry, props))
        else:
            raise ValueError("Use one Polygon and optional probe Points")
    if len(boundaries) != 1:
        raise ValueError("Choose one field Polygon and optional probe Points")

    field, props = boundaries[0]
    if field.is_empty or not field.is_valid or field.interiors:
        raise ValueError("Use a valid field Polygon with one closed outline")
    west, south, east, north = field.bounds
    if not (-180 <= west < east <= 180 and -80 <= south < north <= 84):
        raise ValueError("Export the field boundary in WGS84 longitude/latitude")
    # Approximately 30 m of map context on each side, at the field latitude.
    pad_lat = 30 / 111_320
    pad_lon = pad_lat / math.cos(math.radians((south + north) / 2))
    label = name or props.get("name") or stem
    slug = re.sub(r"[^a-z0-9]+", "-", stem.lower()).strip("-") or "farm-field"
    stations = []
    for index, (probe, info) in enumerate(probes or [(field.representative_point(), {})], 1):
        if probe.is_empty or not field.covers(probe):
            raise ValueError("Every probe Point must lie on or inside the selected field")
        stations.append({
            "id": info.get("probe_id") or f"probe-{index}",
            "wgs84": [probe.x, probe.y],
            "placement": info.get("placement", "provided") if probes else "illustrative",
            "calibration": info.get("calibration", {"dry_raw": 800, "wet_raw": 300}),
        })
    return {
        "field_id": props.get("field_id") or slug,
        "name": label,
        "bbox_wgs84": [west - pad_lon, south - pad_lat, east + pad_lon, north + pad_lat],
        "field_ring_wgs84": [[x, y] for x, y, *_ in field.exterior.coords],
        "probes": stations,
        "description": "User-supplied field geometry. Confirm the probe placement before a field check.",
    }
