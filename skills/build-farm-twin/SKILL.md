---
name: build-farm-twin
description: Compose and open a Soil King field scene in desktop LunCoSim from a prepared data pack and an Arduino or replay feed.
---

# Build a farm Twin

- Use `twin.toml` and the checked-in scenes for the bundled example. For an adapted field, work in its own copy of Soil King, prepare `data/earth`, then run `uv run scripts/author_scene.py` per the [runbook](../../docs/rebuild.md). Use `--grid-sizes` if the grower needs different widths. Review the generated USD and open its default scene in the pinned runtime.
- Use the authored free-flight avatar and the bundled OpenUSD material mapping. Keep `+X` grid east, `+Y` up and `-Z` grid north. Preserve the relative asset paths.
- Follow [probe setup](../../docs/probe.md) for the raw-frame LunCoSim revision. Match each USB port to a manifest probe ID and rebuild the scene when a station’s calibration changes. Keep the primary inspection point first. Forward raw ADC frames only. Calibration and stale detection belong to LunCoSim's `SoilProbe.ProbeFeed`; its `simulated` input switches to the simulated Arduino probe when no board is attached. Rhai owns the watering check. Run a labeled replay before trying the USB path.
- Give the grower the Twin folder, launch command, sources, and the inspection result for the monitored spot.
