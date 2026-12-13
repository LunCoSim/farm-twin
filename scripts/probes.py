"""Shared probe addressing for Earth packs, USD authoring and the serial bridge."""

import math
import re
from zlib import crc32


def probe_path(number):
    return "/World/ProbeFeed" + (str(number) if number > 1 else "")


def producer_id(field_id, probe_id):
    return crc32(f"soil-king/{field_id}/{probe_id}".encode()) or 1


def probe_map(field):
    """Validate the entire routing table before opening devices or writing any ports."""
    by_id, producers = {}, set()
    for number, probe in enumerate(field["probes"], 1):
        key = probe["id"]
        if not isinstance(key, str) or not re.fullmatch(r"[A-Za-z0-9_-]+", key) or key in by_id:
            raise ValueError(f"Invalid or duplicate probe id: {key!r}")
        if probe["prim_path"] != probe_path(number):
            raise ValueError(f"Probe {key} needs scene path {probe_path(number)}")
        x, z = probe["local_xz_m"]
        if not all(math.isfinite(v) for v in (x, z)):
            raise ValueError(f"Invalid coordinates for {key}")
        calibration = probe["calibration"]
        if not isinstance(calibration, dict):
            raise TypeError(f"{key} needs a calibration object")
        dry, wet = calibration.get("dry_raw"), calibration.get("wet_raw")
        if dry == wet or not all(type(v) in (int, float) and 0 <= v <= 1023 for v in (dry, wet)):
            raise ValueError(f"{key} needs distinct 10-bit dry and wet ADC counts")
        producer = producer_id(field["field_id"], key)
        if producer in producers:
            raise ValueError(f"Producer id collision, rename {key}")
        by_id[key] = probe
        producers.add(producer)
    if not by_id:
        raise ValueError("At least one probe is required")
    return by_id
