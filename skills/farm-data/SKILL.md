---
name: farm-data
description: Prepare georeferenced Sentinel-2 vegetation imagery, broad-area SoilGrids context, and normalized probe data for a Soil King Twin.
---

# Farm data

- Use the authorized field polygon and optional probe point in WGS84 GeoJSON. Convert a supplied KML or map export to GeoJSON first. In a farm workspace, run `uv run scripts/prepare_earth.py --field <boundary.geojson> --output data/earth`. The script searches Earth Search for a covering Sentinel-2 L2A acquisition and checks the field pixels. Pin an acquisition with `--scene-id` when the grower needs a specific date.
- An omitted probe produces a named illustrative marker inside the boundary. Check its status, the two alignment anchors, cloud mask, acquisition date, and provenance in `data/earth/sources.json`. Use [the demo config](../../data/field/demo.json) for a pinned, reproducible example.
- Preserve the coarse scale and prediction interval of SoilGrids. Describe NDVI as dated vegetation context. Normalize a probe with site measurements and label samples `bench`, `field`, `recorded` or `synthetic` according to origin. Keep missing and stale states explicit.
