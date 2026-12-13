# Soil King probe setup

## Matching runtime

Use a current LunCoSim `main`. It ships the raw-frame probe model, `assets/models/LunCo/Sensors/SoilProbe/ProbeFeed.mo`, with the `line_id` input the bridge needs.

## Choose a probe

Use one USB serial port per board. The [Earth manifest](../data/earth/sources.json) lists each probe’s ID, local position in metres, scene path, placement and calibration. The first entry drives the inspection and satellite pixel on the dashboard. Other stations show their own source, index or feed warning on the map. They never stand in for a missing primary reading.

| Čenej example | Scene path | Local X, Z in m | Dry / wet counts |
| --- | --- | --- | --- |
| probe-1 | /World/ProbeFeed | 27.5003, 76.2503 | 800 / 300 |
| probe-2 | /World/ProbeFeed2 | 50, −75 | 820 / 320 |

These example locations and reference counts are illustrative. To bring your own field, supply the field polygon and one GeoJSON Point per board in the [rebuild procedure](rebuild.md). Give each point a distinct `probe_id` and a `calibration` object with measured `dry_raw` and `wet_raw`. Preserve point order. Keep your own geometry, readings and calibration in a private farm copy.

## Physical bench check

1. Record the board and sensor models, supply voltage and USB port. Confirm the hardware supports the [sketch](../hardware/soil_probe/soil_probe.ino) and its 10-bit input range. Upload it and inspect the serial monitor at 115200 baud. Expect one decimal ADC count every half second.
2. Record several settled readings at each dry and wet reference. Use distinct representative counts between 0 and 1023. Close the monitor before starting the bridge.
3. Set those values in the relevant probe’s `calibration` in your farm manifest, then [rebuild both scenes](rebuild.md). Reopen the Twin. The scene stores the counts as `parameters:dry_raw` and `parameters:wet_raw` on the probe prim. Editing the JSON alone does not update a loaded model.
4. Use the actual COM ports in one of these commands. A single bare port selects the first probe. The default is bench mode. Reserve `--mode field` for an authorized installation with verified coordinates and calibration.

```sh
uv run hardware/bridge/feed.py serial COM5
uv run hardware/bridge/feed.py serial probe-1=COM5 probe-2=COM7
```

5. Check the terminal for the read-back confirmation on connection. Once three fresh primary samples arrive, click **Mark watered** as you water. Note the time to the first visible change and the verdict. The four-second response window is for the demo.
6. Unplug one USB board. Its index should clear after 1.5 seconds of simulated silence. Confirm the other station keeps updating. Reconnect on the same port and check the new read-back confirmation. A changed port requires restarting with the new mapping. A paused simulation keeps its last state until it resumes.
7. Save the original JSON lines privately, along with the watering time, reference counts and any gaps. Redirect standard output to a private UTF-8 file. Diagnostics go to standard error. Stop the serial reader and wait until both probes report stale. Keep the same field manifest, ADC calibration and probe assignments for playback.

### Replay a serial capture

Use the actual watering time in UTC in place of the example below. Choose one continuous capture session with at least three primary baseline readings and a primary sample at or after watering.

```sh
python hardware/bridge/feed.py --api-port 4318 capture /private/bench.jsonl --watered-utc 2026-08-11T10:00:02Z
```

The bridge validates the complete file before connecting. It accepts the serial adapter’s bench or field ADC rows, orders interleaved probe streams by UTC, and sends each original timestamp and raw value through the same typed ports in **Recorded** mode. Missing time stays empty. Unreadable frames remain unreadable. A long gap can trigger **Insufficient data**. The host schedules playback using its monotonic clock, so very fast samples can still arrive within one simulator tick. Capture files contain private observations and should stay outside the repository. The bundled regular [fixture format](../fixtures/probe/scenarios.json) remains available for synthetic demonstrations.

## What crosses the bridge

The bridge reports receipt time in UTC. An unreadable line has a null raw value. A serial timeout sends no frame. Each board has a stable producer ID derived from the field and probe IDs. On reconnect the bridge resets the line counter with a new line identity. A new connection can replay an earlier timestamp.

```json
{"field_id":"cenej-demo","probe_id":"probe-1","sample_utc":"2026-08-11T10:00:00+00:00","raw":690,"raw_unit":"ADC count","line":1,"mode":"synthetic"}
```

| Input to ProbeFeed | Meaning |
| --- | --- |
| frame_counts, frame_readable | Raw count and whether the line parsed as decimal |
| line_id, line_frames | Connection identity and number of lines received, including malformed lines |
| frame_time_s | Receipt time in UTC Unix seconds |
| feed_mode | 0 idle, 1 synthetic, 2 bench, 3 recorded, 4 field |
| watering_seq | A change marks watering for an external replay |
| simulated | 0 for bridge frames, 1 for the modeled Arduino |

The bridge verifies the first and last raw frame of each replay stream. For live data it compares the preceding line with the runtime before sending the next one. It prints confirmation on connection and recovery.

Both sources pass through the same Modelica `SerialFeed`. It applies the prim’s calibration, rejects malformed, out-of-range or out-of-order samples and detects silence on the simulation clock. Outputs include `wetness`, `sequence`, `valid`, `source_time_s`, `mode`, `raw_counts` and `frames_seen`. The dashboard displays a relative index on a 0–100 scale. This index cannot measure volumetric water content without further calibration.

## Offline checks

- Run `python hardware/bridge/feed.py replay wetting`, `missed` or `stale` against the Čenej example. The wetting fixture stops Probe 2 early. The stale fixture stops Probe 1 while Probe 2 continues. Supply `--trace <file>` after the case name to use a matching private trace.
- In-app cues use a separate `/World/ReplayFeed` with the example calibration. They use the same Modelica model without advancing physical probe timestamps.

A trace replay checks the bridge and verdict. It does not replay a whole LunCoSim session at its original ticks.
