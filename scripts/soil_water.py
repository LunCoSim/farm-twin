"""Load a cached soil profile and run the water balance in LunCoSim's Rhai runtime."""

import argparse
import json
import math
from datetime import date
from pathlib import Path

from runtime import LunCoSim

LAYERS_CM = ((0, 5), (5, 15), (15, 30))
ROOT = Path(__file__).resolve().parents[1]
RESULT_FIELDS = ("storage_mm", "estimated_vwc", "available_water_mm", "used_et_mm", "unmet_et_mm",
                 "deep_percolation_mm")


def validate_profile(profile, manifest):
    if not isinstance(profile, dict):
        raise ValueError("Provide a soil retention profile object.")
    point = manifest["alignment_checks"][1]["lon_lat"]
    location = profile.get("sample_lon_lat") or []
    if len(location) != 2 or any(abs(a - b) > 0.00001 for a, b in zip(location, point)):
        raise ValueError("The soil profile must refer to this field's primary probe position.")
    if storage_limits(profile) is None:
        raise ValueError("The soil profile must contain three valid 0–30 cm retention layers.")
    return profile


def storage_limits(profile):
    """Integrate volumetric retention over a complete 0–30 cm profile, in mm."""
    if not isinstance(profile, dict) or profile.get("unit") != "m3/m3":
        return None
    layers = profile.get("layers", [])
    if len(layers) != len(LAYERS_CM):
        return None
    at_field_capacity = at_wilting_point = 0.0
    for layer, (top, bottom) in zip(layers, LAYERS_CM):
        fc, wp = layer.get("at_33_kpa"), layer.get("at_1500_kpa")
        if (layer.get("top_cm"), layer.get("bottom_cm")) != (top, bottom):
            return None
        if fc is None or wp is None or not 0 < wp < fc < 1:
            return None
        thickness_mm = (bottom - top) * 10
        at_field_capacity += fc * thickness_mm
        at_wilting_point += wp * thickness_mm
    return at_field_capacity, at_wilting_point


def balance(sim, profile, initial_vwc, daily):
    """Run the Twin's Rhai water balance through the native scene-authoring connection."""
    limits = storage_limits(profile)
    if limits is None:
        raise ValueError("A complete ordered SoilGrids retention profile is required.")
    if not 0 <= initial_vwc <= 1:
        raise ValueError("Initial VWC must be a calibrated volumetric fraction from 0 to 1.")
    field_capacity, wilting_point = limits
    depth_mm = LAYERS_CM[-1][1] * 10
    previous = None
    forcing = []
    for row in daily:
        day = date.fromisoformat(row["date"])
        if previous is not None and (day - previous).days != 1:
            raise ValueError("Use consecutive daily inputs in chronological order.")
        previous = day
        rain, irrigation, demand, runoff, rise = (
            float(row[key]) if key != "capillary_rise_mm" else float(row.get(key, 0))
            for key in ("rain_mm", "net_irrigation_mm", "crop_et_mm", "runoff_mm", "capillary_rise_mm"))
        if not all(math.isfinite(x) and x >= 0 for x in (rain, irrigation, demand, runoff, rise)) or runoff > rain:
            raise ValueError("Daily fluxes must be finite and nonnegative, with runoff at most the rainfall.")
        forcing.append({"date": day.isoformat(), "rain_mm": rain, "runoff_mm": runoff,
                        "net_irrigation_mm": irrigation, "crop_et_mm": demand, "capillary_rise_mm": rise})
    source = (ROOT / "scenarios/soil_water.rhai").read_text(encoding="utf-8")
    output = []
    for start in range(0, len(forcing), 60):
        batch = forcing[start:start + 60]
        args = [field_capacity, wilting_point, float(depth_mm), initial_vwc, batch]
        payload = json.dumps(json.dumps(args, allow_nan=False))
        code = source + f"""
let a = parse_json({payload});
for row in daily_balance(a[0], a[1], a[2], a[3], a[4]) {{
    let line = "SOIL_WATER|" + row[0];
    for i in 1..row.len() {{ line += "|" + row[i].to_string(); }}
    print(line);
}}
"""
        answer = sim.command("RunRhai", code=code)
        rows = [line.split("|")[1:] for line in answer["stdout"].splitlines() if line.startswith("SOIL_WATER|")]
        if len(rows) != len(batch):
            raise RuntimeError("LunCoSim did not return each daily water-balance result.")
        for day, *values in rows:
            output.append({"date": day, **dict(zip(RESULT_FIELDS, map(float, values), strict=True))})
        initial_vwc = output[-1]["estimated_vwc"]
    return {"depth_cm": LAYERS_CM[-1][1], "capacity_mm": field_capacity - wilting_point, "days": output}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifest", type=Path, help="Field data/earth/sources.json")
    parser.add_argument("forcing", type=Path, help="JSON list of consecutive daily fluxes in mm")
    parser.add_argument("--initial-vwc", type=float, required=True, help="Calibrated 0–30 cm average, m3/m3")
    parser.add_argument("--port", type=int, default=4317, help="Local LunCoSim authoring API port")
    args = parser.parse_args()
    manifest = json.loads(args.manifest.read_text(encoding="utf-8"))
    daily = json.loads(args.forcing.read_text(encoding="utf-8"))
    try:
        result = balance(LunCoSim(args.port), manifest.get("soil_water", {}), args.initial_vwc, daily)
    except (KeyError, TypeError, ValueError, RuntimeError, OSError) as error:
        parser.exit(2, f"Soil water balance: {error}\n")
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    main()
