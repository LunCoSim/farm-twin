# Farm Twin (Soil King)

A digital twin of a farm in [LunCoSim](https://github.com/LunCoSim/lunco-sim). It shows one 3.92 ha field near Čenej, Serbia, inside a 6 × 6 km landscape, and answers a practical question: **did the water arrive, and if not, where should the farmer look?**

## What is in it

- **Irrigation check.** Play a good watering, a blocked dripper or a silent sensor. The verdict comes from one soil probe: water reached it, inspect the drip line, or not enough readings. A grid shows the water spreading along the drip lines.
- **Field sensors.** Three RS485 sensors (soil at three depths, wind, rain and light) read by LunCoSim itself over USB. Where none is plugged in, the twin uses Open-Meteo or a Modelica stand-in, and the screen says which.
- **Satellite, weather and soil.** Sentinel-2 vegetation maps for nine dates in 2026, the weather of the week before each, SoilGrids soil texture, and the sun at the field's time of day.
- **Farm records.** Blocks and crops, warehouse, people and machines, a work log, and the evidence list for a GLOBALG.A.P. audit. Everything stays on your computer.
- **Tractor and drone.** A drivable tractor and a quadcopter with a modelled battery and motors, flying in the measured wind.
- **Fuel plan.** A diesel estimate for one cultivation pass ([assumptions](equipment/README.md)).

**What is simulated.** The watering tests are simulated. Crop rows, irrigation hardware, probe positions, water spread, buildings and machines are illustrative. The farm records you can fill in as a starter are example entries. This is not an agronomic tool.

## Run it

Build LunCoSim from a current `main`:

```sh
cargo build --bin luncosim
```

Then, from the LunCoSim checkout:

```sh
./target/debug/luncosim --api 4318 --scene /path/to/farm-twin/scene/farm_live.usda
```

- **Sensors** need access to the serial ports (the `dialout` group on Linux). Without any board the screens say so. See [Renke sensors](hardware/renke/README.md).
- **First run:** open **Farm log** and press **Fill in a starter farm**.
- **Look around:** click the warehouse, a block, a probe, the pump or a barn sensor for its data.
- **Drive:** W and S drive the tractor, A and D steer, Space brakes. The drone uses W S A D to move, Q and E to turn, Space and Shift to climb and descend.

## How to read the code

The twin has no code of its own to compile: LunCoSim loads USD scenes, Rhai scripts, Modelica models and HTML/CSS screens.

Start here:

1. [`twin.toml`](twin.toml) names the twin, its scenes, the web hosts it may reach and its test cases.
2. [`scene/farm_live.usda`](scene/farm_live.usda) is the default scene. It layers the vehicles and wind over [`scene/renke.usda`](scene/renke.usda) (sensors and farm screens), which layers over [`scene.usda`](scene.usda) (field, farmstead, cameras, probes).
3. Prims in those scenes attach the scripts in `scenarios/` and the models in `models/`.
4. [`ui/policy.toml`](ui/policy.toml) registers the screens and the side menu.

| Path | What is there |
| --- | --- |
| [`scenarios/inspection.rhai`](scenarios/inspection.rhai) | The irrigation check: probe samples, verdict, replays, camera moves |
| [`scenarios/sensors.rhai`](scenarios/sensors.rhai) | Sensor decoding, weather service, choice of source |
| [`scenarios/farm_log.rhai`](scenarios/farm_log.rhai) | Farm records, warehouse, audit evidence |
| [`scenarios/farm_info.rhai`](scenarios/farm_info.rhai) | Labels over the field and the card for what you click |
| [`scenarios/field_dates.rhai`](scenarios/field_dates.rhai), [`datasets.rhai`](scenarios/datasets.rhai) | Satellite dates, weather, sun |
| [`scenarios/drip.rhai`](scenarios/drip.rhai), [`farm_grid.rhai`](scenarios/farm_grid.rhai), [`soil_water.rhai`](scenarios/soil_water.rhai) | Water spread and daily water balance ([how it works](docs/soil-water.md)) |
| [`models/`](models/README.md) | Modelica: screen values, sensor feeds, drone and tractor |
| `ui/` | Screens as HTML and CSS; [`dashboard.rhai`](ui/dashboard.rhai) fills them, [`perspectives.rhai`](ui/perspectives.rhai) lays out the pages, `runtime_surfaces.json` binds values to them |
| `scene/` | USD layers, shaders, textures, vehicles |
| `scripts/` | Python that prepares data and authors the scenes ahead of time ([rebuild](docs/rebuild.md)) |
| `hardware/` | Sensor notes, Arduino probe sketch and its bridge ([probe setup](docs/probe.md)) |
| `data/`, `fixtures/` | Prepared field, satellite and map data; test probe traces |
| `skills/` | Instructions for AI agents adapting the twin to another field |
| [`AGENTS.md`](AGENTS.md) | Rules for anyone, human or agent, changing the code |

## Check it

One command runs every case listed in [`twin.toml`](twin.toml). From the LunCoSim checkout:

```sh
./target/debug/luncosim test-twin --twin /path/to/farm-twin
```

| Case | What must hold | What it must catch |
| --- | --- | --- |
| `SoilKing::ProbeOutcomes` | Six checks, live and simulated, give the right verdict | A blocked dripper, a silent sensor, a corrupt or unplugged second board |
| `SoilKing::MissingProbeIsInsufficientData` | Without Probe 1 the verdict is "Insufficient data" | A second board standing in for the missing probe |
| `SoilKing::WaterIsConserved` | Reference values, and a water budget that closes over 90 days | A balance that loses its drainage |
| `SoilKing::RecordsSurviveRestart` | The farm log finds its records after it starts again | A log that starts empty. It uses its own files, never your farm log |

The Python tools that prepare data and scenes have offline tests, run from this folder:

```sh
uv run --with shapely python scripts/test_farmyard.py
python scripts/test_soil_water.py
python hardware/bridge/test_capture.py
```

## Use your own field

Supply one WGS84 field polygon as GeoJSON, with probe points if you have them, and follow [rebuild](docs/rebuild.md). Or give an AI agent this repository and your field location: it starts from [`skills/farm-intake`](skills/farm-intake/SKILL.md). Keep private boundaries and readings in your own copy.

## Data and licences

Code, scenes and models: [Apache-2.0](LICENSE). Third-party material keeps its own terms:

| Material | Source and terms |
| --- | --- |
| Vegetation maps and surrounding fields | Contains modified Copernicus Sentinel data (2026), via [Earth Search](https://earth-search.aws.element84.com/v1) |
| Roads, field blocks, buildings (`data/earth/osm_surroundings.json` and what is derived from it) | © [OpenStreetMap](https://www.openstreetmap.org/copyright) contributors, ODbL, 12 December 2026 |
| Weather | [Open-Meteo](https://open-meteo.com/), CC BY 4.0, free tier for non-commercial use |
| Soil texture and water retention | [ISRIC SoilGrids](https://isric.org/explore/soilgrids/), 250 m model, CC BY 4.0 |
| Gravel road texture | [Poly Haven](https://polyhaven.com), CC0 ([details](scene/textures/README.md)) |

Per-file provenance is in [`data/earth/sources.json`](data/earth/sources.json) and [`data/earth/dates/index.json`](data/earth/dates/index.json).
