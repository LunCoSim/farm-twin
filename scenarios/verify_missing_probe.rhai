// Verification `SoilKing::MissingProbeIsInsufficientData`: verification.usda without
// /World/ProbeFeed. The inspection must say so once, and a working second board must not
// stand in for the missing probe. `SoilKing::ProbeOutcomes` runs the same scene with the probe.
const TEST_KIND = "headless";
const OTHER = "/World/ProbeFeed2";
const RUN_S = 12.0;

fn simulation_dependencies(me, ctx) {
    let other = find_path(OTHER);
    #{modelica_entities: [other], entity_reads: [other], entity_writes: [other],
      query_reads: [], required_inputs: []}
}

fn on_start(me, ctx) {
    subscribe("soil_king.verdict");
    this.done = false;
    this.elapsed = 0.0;
    this.lines = 0;
    this.valid_seen = false;
    this.observed = [];
}

fn on_event(me, evt, ctx) {
    if evt.name == "soil_king.verdict" { this.observed.push(evt.value); }
}

fn on_tick(me, ctx) {
    if this.done { return; }
    this.elapsed += dt();
    let other = find_path(OTHER);
    if get(other, "valid") == 1.0 { this.valid_seen = true; }
    if this.elapsed >= 0.55 * (this.lines + 1).to_float() {
        this.lines += 1;
        // The second board gets wetter, as if its spot had been watered.
        let raw = if this.lines < 8 { 685.0 } else { 490.0 };
        cmd("SetPorts", #{target: other, writes: [["frame_counts", raw], ["line_frames", this.lines.to_float()],
            ["frame_readable", 1.0], ["frame_time_s", 1786441000.0 + this.elapsed], ["feed_mode", 2.0]]});
    }
    if this.elapsed < RUN_S { return; }
    this.done = true;
    report_verdict([
        t_true(find_path("/World/ProbeFeed") <= 0, "the primary probe is missing from the scene"),
        t_true(this.valid_seen, "the second board delivers readings"),
        t_true(this.observed == ["INSUFFICIENT"], "one verdict, insufficient data: " + this.observed),
    ], "MISSING PROBE", "SOIL_KING_MISSING_PROBE");
}
