// The last minute of every sensor as line charts in the HUI dashboard. Each line is
// published as a collection of short rotated nodes. A moment without a current
// reading is left as a gap.
const PANEL = "/World/SensorPanel";
const SAMPLES = 41;
const PERIOD = 0.5;
const W = 687.2;
const H = 405.0;

fn charts() {
    [#{id: "wind", model: "WindFeed", valid: "valid", lines: [#{source: "wind_a", port: "wind_speed", colour: "#0f9d92"}]},
     #{id: "moist", model: "SensorFeed", valid: "soil_valid", lines: [#{source: "moist_a", port: "moist1_out", colour: "#c27c0e"}, #{source: "moist_b", port: "moist2_out", colour: "#1a9d5c"}, #{source: "moist_c", port: "moist3_out", colour: "#2f7fd8"}]},
     #{id: "temp", model: "SensorFeed", valid: "soil_valid", lines: [#{source: "temp_a", port: "temp1_out", colour: "#c27c0e"}, #{source: "temp_b", port: "temp2_out", colour: "#1a9d5c"}, #{source: "temp_c", port: "temp3_out", colour: "#2f7fd8"}]},
     #{id: "light", model: "SensorFeed", valid: "rain_valid", lines: [#{source: "light_a", port: "lux_out", colour: "#c99700"}]},
     #{id: "rain", model: "SensorFeed", valid: "rain_valid", lines: [#{source: "rain_a", port: "rain_mm_out", colour: "#2f7fd8"}]},
     #{id: "ec", model: "SensorFeed", valid: "soil_valid", lines: [#{source: "ec_a", port: "ec1_out", colour: "#c27c0e"}, #{source: "ec_b", port: "ec2_out", colour: "#1a9d5c"}, #{source: "ec_c", port: "ec3_out", colour: "#2f7fd8"}]}]
}

fn simulation_dependencies(me, ctx) {
    let feeds = [find_path("/World/WindFeed"), find_path("/World/SensorFeed")];
    let panel = find_path(PANEL);
    #{modelica_entities: feeds + [panel], entity_reads: feeds, entity_writes: [panel],
      query_reads: [], required_inputs: []}
}

fn on_start(me, ctx) { this.clock = PERIOD; this.history = #{}; }

// Whole-number axis limits that keep small signals readable.
fn limits(id, values) {
    let low = ();
    let high = ();
    for v in values {
        if low == () || v < low { low = v; }
        if high == () || v > high { high = v; }
    }
    if low == () { low = 0.0; high = 0.0; }
    switch id {
        "wind" => [0.0, max(5.0, high.ceiling())],
        "moist" => [0.0, max(20.0, (high / 10.0).ceiling() * 10.0)],
        "temp" => { let a = low.floor() - 1.0; [a, max(a + 5.0, high.ceiling() + 1.0)] },
        "ec" => [0.0, max(100.0, (high / 100.0).ceiling() * 100.0)],
        "light" => [0.0, max(100.0, (high / 100.0).ceiling() * 100.0)],
        _ => { let a = low.floor(); [a, max(a + 2.0, high.ceiling())] },
    }
}

// Positions are shares of the plot, so a line stays on its place when the card changes size.
// The plot keeps its W:H shape in the stylesheet, which keeps the angles right.
fn px(x) { ((x * 10.0).round() / 10.0).to_string() + "px" }
fn across(x) { ((x * 100000.0 / W).round() / 1000.0).to_string() + "%" }
fn down(y) { ((y * 100000.0 / H).round() / 1000.0).to_string() + "%" }

// The limit labels sit above and below the value band.
fn rows(values, range, colour) {
    let items = [];
    let step = W / (SAMPLES - 1).to_float();
    let span = range[1] - range[0];
    let previous = ();
    let y = ();
    for i in 0..SAMPLES {
        let v = values[i];
        if v == () { previous = (); continue; }
        y = H - 22.0 - (v - range[0]) / span * (H - 44.0);
        if previous != () {
            let dy = y - previous;
            let length = (step * step + dy * dy).sqrt();
            let angle = (dy / step).atan().to_degrees();
            items.push(#{key: "s" + i, l: across(step * (i.to_float() - 0.5) - length / 2.0),
                t: down((y + previous) / 2.0 - 1.5), w: across(length + 1.0), h: "3px",
                r: ((angle * 10.0).round() / 10.0).to_string() + "deg", c: colour});
        }
        previous = y;
    }
    // Mark the current value.
    if values[SAMPLES - 1] != () {
        items.push(#{key: "now", l: across(W - 5.0), t: down(y - 5.0), w: "10px", h: "10px", r: "0deg", c: colour});
    }
    items
}

fn on_tick(me, ctx) {
    this.clock += dt();
    if this.clock < PERIOD { return; }
    this.clock -= PERIOD;
    let panel = find_path(PANEL);
    if panel <= 0 { return; }
    // The reader reports its own warnings; only its silence has to be noticed here.
    let alive = get(find_path("/World/SensorFeed"), "link_alive");
    let down = alive == () || alive < 0.5;
    cmd("SetRuntimeUiDataSource", #{namespace: "sensor-board", source: "link",
        items: if down { [#{key: "reader", title: "The sensor reader is not running",
            fix: "Open scene/renke.usda with a LunCoSim build that has WatchModbus"}] } else { [] }});
    if down { cmd("SetRuntimeUiDataSource", #{namespace: "sensor-board", source: "alerts", items: []}); }
    let writes = [];
    for chart in charts() {
        let feed = find_path("/World/" + chart.model);
        if feed <= 0 { continue; }
        let current = get(feed, chart.valid);
        let seen = [];
        let kept = [];
        for line in chart.lines {
            if !this.history.contains(line.source) {
                let empty = [];
                for i in 0..SAMPLES { empty.push(()); }
                this.history[line.source] = empty;
            }
            let values = this.history[line.source];
            values.remove(0);
            values.push(if current != () && current > 0.5 { get(feed, line.port) } else { () });
            this.history[line.source] = values;
            for v in values { if v != () { seen.push(v); } }
            kept.push(values);
        }
        let range = limits(chart.id, seen);
        writes.push([chart.id + "_lo", range[0]]);
        writes.push([chart.id + "_hi", range[1]]);
        for k in 0..chart.lines.len() {
            let line = chart.lines[k];
            // Refused until the dashboard surface exists; the next sample retries.
            cmd("SetRuntimeUiDataSource", #{namespace: "sensor-board", source: line.source,
                items: rows(kept[k], range, line.colour)});
        }
    }
    let result = cmd("SetPorts", #{target: panel, writes: writes});
    if !result.ok { throw "Chart axes rejected: " + result; }
}
