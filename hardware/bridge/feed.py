# /// script
# requires-python = ">=3.11"
# dependencies = ["pyserial"]
# ///
"""Send raw Arduino frames or an offline trace to Soil King."""

import argparse
import json
import math
import sys
import time
from concurrent.futures import FIRST_COMPLETED, ThreadPoolExecutor, wait
from datetime import UTC, datetime, timedelta
from pathlib import Path
from threading import Event

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts"))
from probes import probe_map, producer_id
from runtime import LunCoSim

PORTS = {"frame_counts", "line_frames", "line_id", "frame_readable", "frame_time_s",
         "watering_seq", "feed_mode"}
MODES = {"synthetic": 1, "bench": 2, "recorded": 3, "field": 4}


def read_ports(runtime, entity, names):
    result = runtime.command("ReadPorts", api_id=entity, port_names=list(names))
    return {row["name"]: row["value"] for row in result["ports"]}


class Feed:
    def __init__(self, runtime, field_id, probe, mode):
        self.runtime, self.mode = runtime, mode
        self.field_id, self.probe_id = field_id, probe["id"]
        self.producer = producer_id(field_id, self.probe_id)
        path = probe["prim_path"]
        deadline = time.monotonic() + 20
        while time.monotonic() < deadline:
            data = runtime.command("RunRhai", code=f'find_path("{path}")')
            self.entity = int(data["stdout"].strip())
            if self.entity > 0:
                rows = runtime.command("ListPorts", api_id=self.entity)["ports"]
                inputs = {r["name"] for r in rows if r["direction"] in {"in", "inout"}}
                if PORTS <= inputs:
                    break
            time.sleep(.25)
        else:
            raise RuntimeError(f"Open {field_id} with the raw-frame model at {path}. See docs/probe.md")
        self.frames = 0
        self.raw_unit = "ADC count"

    def read(self, *names):
        return read_ports(self.runtime, self.entity, names)

    def write(self, values):
        self.runtime.command("SetPorts", target=self.entity, producer_id=self.producer,
                             writes=[[name, float(value)] for name, value in values.items()])

    def connect(self):
        # Opening a new line permits an earlier recorded UTC, even after a live run.
        state = self.read("frames_seen", "line_id", "simulated")
        if state["simulated"] > .5:
            raise RuntimeError(f"Switch {self.probe_id} out of simulated mode first")
        if state["frames_seen"] > 0:
            self.write({"feed_mode": 0, "line_id": state["line_id"] + 1, "line_frames": 0})
            deadline = time.monotonic() + 8
            while self.read("frames_seen")["frames_seen"] != 0:
                if time.monotonic() >= deadline:
                    raise RuntimeError(f"Resume LunCoSim to open {self.probe_id}")
                time.sleep(.04)
        self.frames = 0

    def mark_watering(self):
        self.write({"watering_seq": self.read("watering")["watering"] + 1})

    def sample(self, raw, timestamp):
        if timestamp.utcoffset() != timedelta(0):
            raise ValueError("Use UTC sample timestamps")
        self.frames += 1  # Count physical lines, including malformed frames.
        self.write({"frame_counts": raw if raw is not None else 0, "line_frames": self.frames,
                    "frame_readable": int(raw is not None), "frame_time_s": timestamp.timestamp(),
                    "feed_mode": MODES[self.mode]})
        row = {"field_id": self.field_id, "probe_id": self.probe_id,
               "sample_utc": timestamp.isoformat(), "raw": raw, "raw_unit": self.raw_unit,
               "line": self.frames, "mode": self.mode}
        sys.stdout.write(json.dumps(row) + "\n")
        sys.stdout.flush()

    def read_back(self, raw, stamp):
        actual = self.read("frames_seen", "raw_counts", "source_time_s", "mode", "valid")
        return (actual["frames_seen"] == self.frames and actual["raw_counts"] == raw
                and actual["mode"] == MODES[self.mode] and actual["valid"] == 1
                and math.isclose(actual["source_time_s"], stamp.timestamp(), rel_tol=0, abs_tol=.001))

    def verify(self, raw, stamp):
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline:
            if self.read_back(raw, stamp):
                return
            time.sleep(.04)
        raise RuntimeError(f"{self.probe_id} frame {self.frames} missing or invalid")


def capture_events(lines, field, watered_utc):
    """Validate original serial JSONL before writing any port. Preserve gaps and bad frames."""
    probes = probe_map(field)
    primary = next(iter(probes))
    mark = datetime.fromisoformat(watered_utc)
    if mark.utcoffset() != timedelta(0):
        raise ValueError("Supply the observed watering time in UTC")
    events, last = [], {}
    for number, line in enumerate(lines, 1):
        row = json.loads(line)
        key, raw = row["probe_id"], row["raw"]
        stamp = datetime.fromisoformat(row["sample_utc"])
        if (row["field_id"] != field["field_id"] or key not in probes
                or row["mode"] not in ("bench", "field") or row["raw_unit"] != "ADC count"
                or stamp.utcoffset() != timedelta(0) or (raw is not None and type(raw) is not int)):
            raise ValueError(f"Unexpected serial data at row {number}")
        if key in last and (stamp <= last[key][0] or row["mode"] != last[key][1]):
            raise ValueError(f"Duplicate, reversed or mixed-source capture at row {number}")
        last[key] = (stamp, row["mode"])
        events.append((stamp, key, raw))
    if sum(t < mark and key == primary and raw is not None for t, key, raw in events) < 3:
        raise ValueError("Capture needs three primary readings before watering")
    if last[primary][0] < mark:
        raise ValueError("Capture ends before watering")
    # Concurrent serial readers can interleave. Mark before a simultaneous sample.
    events.append((mark, None, None))
    return sorted(events, key=lambda e: (e[0], e[1] is not None))


def play_capture(runtime, field, events):
    probes = probe_map(field)
    primary = next(iter(probes))
    feeds = {key: Feed(runtime, field["field_id"], probes[key], "recorded")
             for key in dict.fromkeys(e[1] for e in events) if key is not None}
    for feed in feeds.values():
        state = feed.read("mode", "valid")
        if state["mode"] in (2, 4) and state["valid"] == 1:
            raise RuntimeError("Stop the live serial adapter and wait for stale before replay")
    for feed in feeds.values():
        feed.connect()
    start = time.monotonic()
    for stamp, key, raw in events:
        time.sleep(max(0, start + (stamp - events[0][0]).total_seconds() - time.monotonic()))
        if key is None:
            feeds[primary].mark_watering()
        else:
            feeds[key].sample(raw, stamp)


def capture(args, runtime, field):
    with args.trace.open(encoding="utf-8-sig") as lines:
        events = capture_events(lines, field, args.watered_utc)
    play_capture(runtime, field, events)


def replay(args, runtime, field):
    fixture = json.loads(args.trace.read_text(encoding="utf-8"))
    probes = probe_map(field)
    primary = next(iter(probes))
    streams = fixture["cases"][args.case]
    if (fixture["field_id"] != field["field_id"] or fixture["probe_id"] != primary
            or primary not in streams or not streams.keys() <= probes.keys()):
        raise ValueError("Trace field and probe ids must match the Twin manifest")
    mode = fixture["mode"]
    if mode not in {"synthetic", "recorded"}:
        raise ValueError("A replay must be marked synthetic or recorded")
    interval = float(fixture["sample_interval_s"])
    mark = fixture["water_after_samples"]
    if not 0 < interval <= 1 or type(mark) is not int or not 3 <= mark < len(streams[primary]):
        raise ValueError("Replay needs three baseline samples and a valid sample cadence")
    if any(not values or any(type(v) is not int for v in values) for values in streams.values()):
        raise ValueError("Each replay stream needs integer counts")
    epoch = datetime.fromisoformat(fixture["source_epoch_utc"])
    if epoch.utcoffset() != timedelta(0):
        raise ValueError("Replay timestamps must be UTC")
    feeds = {key: Feed(runtime, field["field_id"], probes[key], mode) for key in streams}
    for feed in feeds.values():
        feed.raw_unit = fixture.get("raw_unit", feed.raw_unit)
        feed.connect()
    start = time.monotonic()
    for index in range(max(map(len, streams.values()))):
        time.sleep(max(0, start + index * interval - time.monotonic()))
        if index == mark:
            feeds[primary].mark_watering()
        stamp = epoch + timedelta(seconds=interval * index)
        for key, values in streams.items():
            if index < len(values):
                feeds[key].sample(values[index], stamp)
        for key, values in streams.items():
            if index in (0, len(values) - 1):
                feeds[key].verify(values[index], stamp)
    time.sleep(max(0, start + mark * interval + 4.5 - time.monotonic()))


def devices(specs, probes):
    ports = {}
    for spec in specs:
        key, sep, port = spec.partition("=")
        if not sep and len(specs) == 1:
            key, port = next(iter(probes)), spec
        if not port or key not in probes or key in ports:
            raise ValueError("Give each board one distinct probe id, e.g. probe-1=COM5 probe-2=COM7")
        if port.casefold() in {p.casefold() for p in ports.values()}:
            raise ValueError(f"Serial device {port} is already assigned")
        ports[key] = port
    return ports


def frames(device, stopped):
    """A read timeout can split a line. Never turn a timeout into a sample."""
    line = bytearray()
    overflow = False
    while not stopped.is_set():
        byte = device.read(1)
        if byte == b"\n":
            token = line.strip()
            yield int(token) if not overflow and token.isdigit() and len(token) <= 10 else None
            line.clear()
            overflow = False
        elif byte:
            if len(line) < 64:
                line.extend(byte)
            else:
                overflow = True


def read_board(feed, port, baud, stopped, open_port):
    # One worker per port. USB resets, blocked reads and reopening one port
    # cannot delay the other boards. The model owns all validity decisions.
    warned = False
    while not stopped.is_set():
        try:
            board = open_port(port, baud, timeout=.2)
            warned = False
        except OSError as error:
            if not warned:
                print(f"{feed.probe_id}: waiting for {port} ({error})", file=sys.stderr)
                warned = True
            stopped.wait(1)
            continue
        with board:
            feed.connect()
            print(f"{feed.probe_id}: connected to {port}", file=sys.stderr)
            stream = frames(board, stopped)
            previous = None
            verified = False
            while not stopped.is_set():
                try:
                    raw = next(stream)
                except StopIteration:
                    return
                except OSError as error:
                    print(f"{feed.probe_id}: disconnected ({error})", file=sys.stderr)
                    break
                stamp = datetime.now(UTC)
                # Check the preceding line without holding up the next receipt for a solver tick.
                confirmed = previous is not None and feed.read_back(*previous)
                if confirmed and not verified:
                    print(f"{feed.probe_id}: LunCoSim confirmed mode {MODES[feed.mode]}, valid 1, "
                          f"raw {previous[0]} and UTC {previous[1].isoformat()} within 1 ms", file=sys.stderr)
                verified = confirmed
                feed.sample(raw, stamp)
                previous = (raw, stamp) if raw is not None else None
        stopped.wait(.5)


def serial_feed(args, runtime, field):
    import serial

    probes = probe_map(field)
    ports = devices(args.devices, probes)
    feeds = {key: Feed(runtime, field["field_id"], probes[key], args.mode) for key in ports}
    stopped = Event()
    print("Use Mark watered in LunCoSim after three baseline samples. Ctrl+C stops.", file=sys.stderr)
    with ThreadPoolExecutor(max_workers=len(ports)) as pool:
        jobs = [pool.submit(read_board, feeds[k], port, args.baud, stopped, serial.Serial)
                for k, port in ports.items()]
        try:
            while not stopped.is_set():
                done, _ = wait(jobs, timeout=.25, return_when=FIRST_COMPLETED)
                for job in done:
                    job.result()
                    stopped.set()
        finally:
            stopped.set()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--api-port", type=int, default=4318)
    parser.add_argument("--manifest", type=Path, default=ROOT / "data/earth/sources.json")
    commands = parser.add_subparsers(dest="command", required=True)
    saved = commands.add_parser("replay")
    saved.add_argument("case", choices=("wetting", "missed", "stale"))
    saved.add_argument("--trace", type=Path, default=ROOT / "fixtures/probe/scenarios.json")
    recorded = commands.add_parser("capture", help="Replay original serial JSON lines with original timing")
    recorded.add_argument("trace", type=Path)
    recorded.add_argument("--watered-utc", required=True, help="Observed watering timestamp in UTC")
    live = commands.add_parser("serial")
    live.add_argument("devices", nargs="+", metavar="ID=PORT", help="one COM port or several probe-id=port pairs")
    live.add_argument("--baud", type=int, default=115200)
    live.add_argument("--mode", choices=("bench", "field"), default="bench")
    options = parser.parse_args()
    manifest = json.loads(options.manifest.read_text(encoding="utf-8"))
    sim = LunCoSim(options.api_port)
    try:
        handlers = {"replay": replay, "capture": capture, "serial": serial_feed}
        handlers[options.command](options, sim, manifest)
    except (KeyError, TypeError, ValueError, RuntimeError, OSError) as error:
        parser.error(str(error))
    except KeyboardInterrupt:
        pass
