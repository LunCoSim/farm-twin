// Drive the same raw inputs as the USB bridge. Only Probe 1 triggers the inspection.
const TEST_KIND = "headless";
const PROBE = "/World/ProbeFeed";
const OTHER = "/World/ProbeFeed2";

fn simulation_dependencies(me, ctx) {
    let probes = [find_path(PROBE)];
    let other = find_path(OTHER);
    if other > 0 { probes.push(other); }
    #{modelica_entities: probes, entity_reads: probes, entity_writes: probes,
      query_reads: [], required_inputs: []}
}

fn on_start(me, ctx) {
    subscribe("soil_king.verdict");
    this.elapsed = 0.0;
    this.case_started = 0.0;
    this.step = 0;
    this.phase_index = 0;
    this.lines = 0;
    this.other_lines = 0;
    this.observed = [];
    this.checks = [];
    this.done = false;
    this.marked = false;
}

fn on_event(me, evt, ctx) {
    if evt.name == "soil_king.verdict" { this.observed.push(evt.value); }
}

fn write_probe(probe, writes) {
    let result = cmd("SetPorts", #{target: probe, writes: writes});
    if !result.ok {
        fail_fast("Typed probe input rejected: " + result, "SOIL KING", "SOIL_KING_VERIFICATION");
    }
}

fn frame(counts, lines, stamp, readable) {
    [["frame_counts", counts], ["line_frames", lines.to_float()], ["frame_readable", readable],
     ["frame_time_s", stamp], ["feed_mode", 2.0]]
}

fn on_tick(me, ctx) {
    if this.done { return; }
    this.elapsed += dt();
    let probe = find_path(PROBE);
    let other = find_path(OTHER);
    if probe < 0 || get(probe, "wetness") == () { return; }
    let since = this.elapsed - this.case_started;
    if this.phase_index < 4 {
        if since < 0.55 * (this.step + 1).to_float() { return; }
        this.step += 1;
        let n = this.step;
        let phase = this.phase_index;
        let stamp = 1786441000.0 + this.elapsed;
        if n <= 13 {
            // Corrupt one secondary frame, then unplug only that board.
            if other > 0 {
                if phase == 0 && n == 3 {
                    this.checks.push(t_true(get(other, "valid") == 0.0 && get(probe, "valid") == 1.0,
                        "corrupt second board leaves the first valid"));
                }
                if phase == 0 && n == 10 {
                    this.checks.push(t_true(get(other, "valid") == 0.0 && get(other, "frames_seen") == 4.0
                        && get(probe, "valid") == 1.0 && get(probe, "sequence") > get(other, "sequence"),
                        "a silent second board cannot stop Probe 1"));
                }
                if phase == 2 && n == 10 {
                    this.checks.push(t_true(get(other, "valid") == 1.0 && get(probe, "valid") == 0.0,
                        "Probe 2 recovers independently while Probe 1 is unplugged"));
                }
                if phase != 0 || n <= 4 {
                    this.other_lines += 1;
                    let ok = if phase == 0 && n == 2 { 0.0 } else { 1.0 };
                    write_probe(other, frame(570.0, this.other_lines, stamp, ok));
                }
            }
            // Disconnect after watering, or resume too late for two fresh response samples.
            let send = switch phase {
                2 => n <= 5,
                3 => n <= 6 || n == 12,
                _ => true
            };
            if send {
                this.lines += 1;
                let raw = if phase == 0 && n >= 5 { 490.0 } else { 685.0 };
                let writes = frame(raw, this.lines, stamp, 1.0);
                if n == 5 { writes.push(["watering_seq", (phase + 1).to_float()]); }
                write_probe(probe, writes);
            }
            return;
        }
        if phase < 3 { write_probe(probe, [["feed_mode", 0.0]]); }
        else { write_probe(probe, [["simulated", 1.0]]); }
        this.phase_index += 1;
        this.step = 0;
        this.case_started = this.elapsed;
        return;
    }
    if this.phase_index == 4 && since >= 3.0 && this.observed.len() == 4 && !this.marked {
        write_probe(probe, [["watering_seq", 5.0]]);
        this.marked = true;
        return;
    }
    if this.phase_index == 4 && this.observed.len() == 5 {
        write_probe(probe, [["fault_stale", 1.0]]);
        this.phase_index = 5;
        this.case_started = this.elapsed;
        this.marked = false;
        return;
    }
    if this.phase_index == 5 && since >= 3.0 && !this.marked {
        write_probe(probe, [["watering_seq", 6.0]]);
        this.marked = true;
        return;
    }
    if this.observed.len() < 6 && since < 12.0 { return; }
    this.done = true;
    this.checks.push(t_true(this.observed == ["WETTING", "INSPECT", "INSUFFICIENT", "INSUFFICIENT",
                                               "WETTING", "INSUFFICIENT"],
                            "probe outcomes (live, then simulated): " + this.observed));
    report_verdict(this.checks, "SOIL KING", "SOIL_KING_VERIFICATION");
}
