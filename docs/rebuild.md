# Rebuild

The bundled build already has these files. The preparation scripts never download anything themselves: each source is a dataset in [Assets.toml](../Assets.toml), and LunCoSim's `lunco-assets` tool fetches it into `.cache/`. Build that tool once in a LunCoSim checkout (`cargo build -p lunco-assets`), then put it on your `PATH` or set `LUNCO_ASSETS` to it.

Run `uv run scripts/prepare_earth.py` to get the pinned Sentinel-2 scene and re-derive the local texture and manifest.

For your own field, make a separate copy of the Twin and run this from that copy. The GeoJSON contains one WGS84 field polygon and optional probe points inside it. Give each point its own ID and calibration as shown in the [example GeoJSON](../data/field/field.geojson). The first point is the inspection site.

```sh
uv run scripts/prepare_earth.py --field /path/to/field.geojson --output data/earth
```

The script looks up a covering Sentinel‑2 acquisition and checks for usable field pixels. Add `--scene-id <Sentinel-2-item>` to pin a date. If the GeoJSON has no probe point, the generated manifest and geometry identify the placeholder as illustrative. Use the in-app replays to check the new scene before connecting the actual probe. [Earth Search API](https://earth-search.aws.element84.com/v1/api.html)

When the new Twin opens, the verdict panel shows the new field’s acquisition date, NDVI and SoilGrids interval from its prepared data. **Prev** and **Next** appear only when the Twin has a prepared date catalogue for that boundary, primary probe and base acquisition.

Give the farm copy its own `name` and a new `uuid` in `twin.toml` so it opens separately from the Čenej example.

Start a separate LunCoSim authoring instance using `--api 4317 --no-load-default-scene` with its normal application assets. Run `uv run scripts/author_scene.py --port 4317 --output <fresh-directory>`. The Layers stepper includes both authored sizes and a coarser overview (an intermediate size when the larger step is already 100 m). To author different grid sizes, add `--grid-sizes 15 7.5`, in metres. Review the two root scenes and the generated layers under `scene/`, including `scene/vehicles/tractor_visual.usda`. Copy those files to their matching paths under the Twin root, keeping the other vehicle files. Rebuild the obstacle layer with `uv run --with shapely python scripts/author_colliders.py`. If the barn, tractor or drone position changed in `scripts/cenej.py`, run `uv run --with shapely python scripts/place_homestead.py` so the rooftop sensors, labels and vehicles follow. Keep the data paths relative to the Twin. Open the result with the launch instructions in [README](../README.md#run-the-live-farm-linux) and rerun verification.
