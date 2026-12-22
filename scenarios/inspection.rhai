// Soil King demo policy. Relative wetness is local to one calibrated probe.
import "replay_fixture" as fixture;
import "farm_grid" as grid;
import "cultivation_plan" as plan;
import "drip" as drip;
import "probe_chart" as chart;

const PROBE = "/World/ProbeFeed";
const MARKER = "/World/ProbeLabel";
const WINDOW_S = 4.0;
const MIN_RISE = 0.10;
const MISSING_AFTER_S = 3.0;

fn simulation_dependencies(me, ctx) {
    let probe = find_path(PROBE);
    let marker = find_path(MARKER);
    // A scene may lack the probe or its label; an unknown id would reject this whole script.
    let reads = [];
    let writes = [];
    let models = [];
    if probe > 0 { reads.push(probe); models.push(probe); }
    if marker > 0 { reads.push(marker); writes.push(marker); }
    let demo = find_path("/World/ReplayFeed");
    if demo > 0 { models.push(demo); reads.push(demo); writes.push(demo); }
    for station in extra_stations() {
        models.push(station.sensor);
        reads.push(station.sensor);
        reads.push(station.label);
        writes.push(station.label);
    }
    let panel = find_path("/World/FarmPanel");
    if panel > 0 {
        models.push(panel);
        writes.push(panel);
        for path in ["/World/SentinelMap","/World/Farm/Beds","/World/Farm/Station","/World/ProbeMarker"] {
            writes.push(find_path(path));
        }
    }
    for option in grid::targets() {
        if option.inspect > 0 { writes.push(option.inspect); }
        if option.lines > 0 { writes.push(option.lines); }
        for band in option.bands { if band > 0 { writes.push(band); } }
    }
    let operation = plan::targets();
    if operation.area > 0 { reads.push(operation.area); }
    if operation.route > 0 { writes.push(operation.route); }
    #{modelica_entities: models, entity_reads: reads, entity_writes: writes,
      query_reads: [], required_inputs: []}
}

fn extra_stations() {
    let stations = [];
    let i = 2;
    loop {
        let sensor = find_path("/World/ProbeFeed" + i);
        let label = find_path("/World/ProbeLabel" + i);
        if sensor <= 0 || label <= 0 { break; }
        stations.push(#{sensor:sensor, label:label, seq:-1.0, mode:-1.0});
        i += 1;
    }
    stations
}

fn update_stations(stations) {
    for i in 0..stations.len() {
        let p = stations[i];
        let seq = get(p.sensor, "sequence");
        let mode = get(p.sensor, "mode");
        if seq == () || mode == () || (p.seq == seq && p.mode == mode) { continue; }
        stations[i].seq = seq;
        stations[i].mode = mode;
        let name = get(p.label, "UsdBillboard.template");
        if name == () { continue; }
        let source = switch mode.to_int() {
            1 => "Simulated", 2 => "Bench", 3 => "Recorded", 4 => "Field", _ => ""
        };
        let status = if get(p.sensor, "valid") == 1.0 {
            "Index " + wetness_points(get(p.sensor, "wetness"))
        } else { "Check feed" };
        let title = if source == "" { name } else { name + " | " + source + " | " + status };
        cmd("SetSceneView", #{batches: [#{target: p.label, writes: [
            #{property: "billboard.text", value: #{Text: #{value: title}}}
        ]}]});
    }
    stations
}

fn on_start(me, ctx) {
    this.stations = extra_stations();
    this.demo = find_path("/World/ReplayFeed");
    this.probe = -1;
    this.clock = 0.0;
    this.sequence = 0.0;
    this.event = 0.0;
    this.recent = [];
    this.recent_times = [];
    this.chart = ();
    this.chart_published = false;
    this.drip_published = ();
    this.after = [];
    this.source_time = 0.0;
    this.checking = false;
    this.waiting_for_baseline = true;
    this.mode = "Awaiting input";
    this.grid = grid::new_view();
    this.layers_open = false;
    this.panel = find_path("/World/FarmPanel");
    this.last_panel = ();
    this.decision = 0;
    this.threshold = MIN_RISE;
    this.baseline = 0.0;
    this.change = 0.0;
    subscribe("runtime.ui.action");
    this.plan_active = false;
    this.plan_area = ();
    this.plan_route = -1;
    this.plan_visible = false;
    this.external_sequence = 0.0;
    this.external_mode = 0;
    this.external_active = false;
    this.local_source = false;
    this.replay = ();
    this.next_replay = ();
    this.mark_watered = false;
    this.replay_enabled = ();
    this.water_enabled = ();
}

// The native display is a projection of scenario state. Its ports never drive the sensor.
fn number(flag) { if flag { 1.0 } else { 0.0 } }
fn update_controls(state) {
    let external_active = state.external_active;
    let busy = state.replay != () || state.checking;
    state.replay_enabled = !busy && !external_active;
    let live_probe = state.external_mode == 2 || state.external_mode == 4;
    state.water_enabled = !busy && !state.local_source && external_active && live_probe
        && state.recent.len() >= 3;
    if state.panel <= 0 || state.plan_area == () { return state; }

    if state.plan_visible != state.plan_active {
        let lines = grid::visibility(state.plan_route, state.plan_active);
        let pin = grid::visibility(find_path(MARKER), !state.plan_active);
        let layers = [lines,pin];
        for p in state.stations { layers.push(grid::visibility(p.label, !state.plan_active)); }
        for path in ["/World/Farm/Beds","/World/Farm/Station","/World/ProbeMarker"] {
            layers.push(grid::visibility(find_path(path), !state.plan_active));
        }
        let result = cmd("SetSceneView", #{batches: layers});
        if !result.ok { throw "Could not switch farm view: " + result; }
        state.plan_visible = state.plan_active;
    }
    let code = state.decision;
    let kind = if state.local_source { 1 } else { state.external_mode };
    if state.checking { code = 2; }
    else if state.waiting_for_baseline && kind > 0 { code = 1; }
    // A completed trace retains its verdict. A bench or field source must remain fresh.
    let completed_trace = (kind == 1 || kind == 3) && (code == 3 || code == 4);
    if !state.local_source && !completed_trace && kind > 0 && !external_active && !state.checking { code = 5; }
    let has_sample = !state.recent.is_empty() && code != 5 && (state.local_source || external_active || completed_trace);
    let latest = if has_sample { state.recent[state.recent.len()-1] } else { 0.0 };
    let sample_time = if has_sample { state.source_time } else { 0.0 };
    let delta = if state.checking { latest - state.baseline } else { state.change };
    let left = if state.checking { (max(0.0, WINDOW_S-state.clock+state.started)*10.0).round()/10.0 } else { 0.0 };
    let stage = grid::stage(state.grid);
    if state.chart != state.chart_published {
        let result = cmd("SetRuntimeUiDataSource", #{namespace: "soil-king", source: "probe_trace",
            items: chart::rows(state.chart, WINDOW_S)});
        if result.ok { state.chart_published = state.chart; }
    }
    let frame = [state.grid.band, state.grid.missed];
    if frame != state.drip_published {
        let items = if state.grid.band > 0 {
            drip::section(state.grid.band.to_float()/4.0, get(state.panel, "soil_storage_mm"), state.grid.missed)
        } else { [] };
        let result = cmd("SetRuntimeUiDataSource", #{namespace:"soil-king",source:"drip_section",items:items});
        if result.ok { state.drip_published = frame; }
    }
    let key = [frame,code,kind,latest,delta,left,state.plan_active,stage,state.grid.selected,state.grid.limit,state.grid.satellite,
        state.grid.playing,state.replay_enabled,state.water_enabled,state.recent.len(),has_sample,
        sample_time,state.layers_open,state.chart != ()];
    if key == state.last_panel { return state; }
    let fuel = plan::estimate(state.plan_area);
    let writes = [["decision",code.to_float()],["source_kind",kind.to_float()],["stage",stage.to_float()],
        ["wetness",latest],["delta_points",100.0*delta],["rise_target",100.0*state.threshold],
        ["level_start",100.0*state.baseline],["selected_grid",state.grid.selected.to_float()],
        ["grid_limit",state.grid.limit.to_float()],["overlay",number(state.grid.satellite)],["budget",number(state.plan_active)],
        ["can_play",number(state.replay_enabled)],["can_mark",number(state.water_enabled)],
        ["running",number(state.grid.playing)],["remaining",left],["ready_samples",state.recent.len().to_float()],
        ["sensor_ready",number(has_sample)],["sample_time_s",sample_time],["layers_open",number(state.layers_open)],
        ["drip_minutes",state.grid.band.to_float()/4.0],["drip_missed",number(state.grid.missed)],
        ["chart_ready",number(state.chart != ())],
        ["diesel",fuel.base],["rate",fuel.rate],["low_l",fuel.low],["high_l",fuel.high]];
    let result = cmd("SetPorts", #{target:state.panel,writes:writes});
    if !result.ok { throw "Farm panel update rejected: " + result; }
    state.last_panel = key;
    state
}

// The free-flight avatar returns to the authored farm overview, wherever free flight left it.
fn farm_view() {
    cmd("ObserveAvatar", #{});
    let result = cmd("MoveAvatarToCamera", #{camera: find_path("/World/FarmOverview")});
    if !result.ok { print(`Farm view: ${result}`); }
}

fn on_event(me, evt, ctx) {
    let action = if evt.name == "runtime.ui.action" { evt.value.action }
        else if evt.name == "tutorial.action" { evt.value } else { return; };
    if action == () || !action.starts_with("soil_king.") { return; }
    if action == "soil_king.home" { farm_view(); return; }
    let camera = switch action { "soil_king.probe" => "Probe", "soil_king.yard" => "Farmyard", _ => "" };
    if camera != "" {
        if camera == "Probe" { this.plan_active = false; }
        cmd("SetUserCamera", #{name:camera});
        return;
    }
    if action == "soil_king.plan" && this.plan_area != () && this.replay == () && !this.checking {
        this.plan_active = !this.plan_active;
        if this.plan_active { farm_view(); }
        return;
    }
    if action == "soil_king.irrigation" { this.plan_active = false; return; }
    if this.plan_active { return; }
    this.grid.limit = 0;
    if action in ["soil_king.grid_finer","soil_king.grid_coarser","soil_king.grid_toggle"] {
        this.grid = grid::choose(this.grid, action, [get(this.panel,"size_a"),
            get(this.panel,"size_b"),get(this.panel,"size_c")]);
    }
    if action == "soil_king.layers" { this.layers_open = !this.layers_open; return; }
    this.grid = grid::resize_or_scrub(this.grid, action, this.clock, this.grid.band > 0);
    if action == "soil_king.watered" && this.water_enabled == true { this.mark_watered = true; }
    if this.replay_enabled == true {
        this.next_replay = switch action {
            "soil_king.wetting" => "wetting", "soil_king.missed" => "missed",
            "soil_king.stale" => "stale", _ => this.next_replay
        };
        if action == "soil_king.animate" && this.grid.band == 0 { this.next_replay = "wetting"; }
    }
}

fn mean(values) {
    let sum = 0.0;
    for value in values { sum += value; }
    sum / values.len().to_float()
}

fn wetness_points(value) { r2(value * 100.0) }

fn label_probe(text) {
    let marker = find_path(MARKER);
    if marker > 0 {
        let authored = get(marker, "UsdBillboard.template");
        let label = if authored == () { "PROBE 1" } else { authored };
        cmd("SetSceneView", #{batches: [#{target: marker, writes: [
            #{property: "billboard.text", value: #{Text: #{value: label + " | " + text}}}
        ]}]});
    }
}

fn finish(state, code, title, evidence) {
    state.checking = false;
    state.grid.inspect = code == "INSPECT";
    state.decision = switch code { "WETTING" => 3, "INSPECT" => 4, _ => 5 };
    state.replay = ();
    state.waiting_for_baseline = false;
    let marker_text = switch code {
        "WETTING" => "Wetting observed", "INSPECT" => "Inspect this spot", _ => "Check the feed"
    };
    label_probe(marker_text);
    print("SOIL_KING " + code + " | " + state.mode + " | " + title + " | " + evidence);
    emit("soil_king.verdict", code);
    state
}

fn on_tick(me, ctx) {
    this.clock += dt();
    if this.plan_area == () {
        let operation = plan::targets();
        if operation.area > 0 && operation.route > 0 {
            let area = get(operation.area, "UsdBillboard.template");
            if area != () {
                this.plan_area = parse_float(area);
                this.plan_route = operation.route;
            }
        }
    }
    if this.panel > 0 { this.grid = grid::update(this.grid, !this.plan_active, this.clock); }
    this.stations = update_stations(this.stations);
    if this.probe < 0 { this.probe = find_path(PROBE); }
    if this.probe < 0 {
        // Say so once. No other station answers for the primary probe.
        if this.decision != 5 && this.clock >= MISSING_AFTER_S {
            this.mode = "No probe";
            this = finish(this, "INSUFFICIENT", "Insufficient data", "Probe 1 is missing from this field.");
            this.waiting_for_baseline = true;
        }
        this = update_controls(this);
        return;
    }
    let seq = get(this.probe, "sequence");
    let event = get(this.probe, "watering");
    let valid = get(this.probe, "valid");
    let wetness = get(this.probe, "wetness");
    let mode = get(this.probe, "mode");
    let source_time = get(this.probe, "source_time_s");
    if seq == () || event == () || valid == () || wetness == () || mode == () || source_time == () { return; }

    let external_mode = mode.to_int();
    let new_external_sample = seq != this.external_sequence;
    let external_reset = !this.local_source && this.external_mode != external_mode;
    if valid != 1.0 || external_mode == 0 || external_reset {
        this.external_active = false;
    }
    if new_external_sample && valid == 1.0 && external_mode > 0 { this.external_active = true; }
    this.external_sequence = seq;
    this.external_mode = external_mode;
    let external_active = this.external_active;
    if !this.local_source && !this.checking && (external_mode == 2 || external_mode == 4) {
        if !external_active && this.decision != 5 {
            this.grid.inspect = false;
            this.decision = 5;
            this.recent = [];
            this.recent_times = [];
            this.waiting_for_baseline = true;
            label_probe("Check the feed");
        } else if external_active && this.decision == 5 && this.waiting_for_baseline {
            this.decision = 0;
            label_probe("Collecting a baseline");
        }
    }
    if this.next_replay != () {
        if !external_active && this.demo > 0 {
            let config = fixture::configuration();
            this.replay = #{samples: fixture::samples(this.next_replay), config: config,
                scenario: this.next_replay, next: 0, due: this.clock,
                first: get(this.demo, "frames_seen"), event: 0.0,
                epoch: max(config.source_time, get(this.demo, "source_time_s") + config.interval)};
            farm_view();
            this.grid = grid::reset(this.grid);
            this.grid.satellite = false;
            if this.grid.selected < 0 { this.grid.selected = this.grid.previous; }
            this.decision = 0;
            this.local_source = true;
            this.mode = "Simulated replay";
            this.recent = [];
            this.recent_times = [];
            this.chart = ();
            this.sequence = get(this.demo, "sequence");
            this.event = 0.0;
            this.waiting_for_baseline = true;
            label_probe("Collecting a baseline");
        }
        this.next_replay = ();
    }
    if this.local_source && new_external_sample && external_active {
        this.local_source = false;
        this.plan_active = false;
        this.grid = grid::reset(this.grid);
        this.decision = 0;
        if this.replay != () {
            this = finish(this, "INSUFFICIENT", "Insufficient data", "An external feed started during the replay.");
        }
        this.recent = [];
        this.recent_times = [];
        this.chart = ();
        this.sequence = -1.0;
        this.event = event;
        this.waiting_for_baseline = true;
        label_probe("Collecting a baseline");
    }
    if this.local_source {
        if this.replay == () {
            this = update_controls(this);
            return;
        }
        let replay = this.replay;
        let config = replay.config;
        let seen = get(this.demo, "frames_seen");
        if replay.next < replay.samples.len() && this.clock >= replay.due
                && seen >= replay.first + replay.next.to_float() {
            let raw = replay.samples[replay.next].to_float();
            let stamp = replay.epoch + replay.next.to_float() * config.interval;
            let writes = [["frame_counts",raw],["line_frames",seen+1.0],
                ["frame_readable",1.0],["frame_time_s",stamp],["feed_mode",1.0]];
            let result = cmd("SetPorts", #{target: this.demo, writes: writes});
            if !result.ok { throw "Offline probe input rejected: " + result; }
            if replay.next == config.water_after {
                replay.event = 1.0;
                if replay.scenario != "stale" {
                    this.grid = grid::start(this.grid, this.clock);
                    this.grid.missed = replay.scenario == "missed";
                }
            }
            replay.next += 1;
            replay.due += config.interval;
            this.replay = replay;
        }
        seq = get(this.demo, "sequence");
        event = replay.event;
        valid = get(this.demo, "valid");
        wetness = get(this.demo, "wetness");
        mode = 1.0;
        source_time = get(this.demo, "source_time_s");
    }

    let new_mode = switch mode.to_int() {
        1 => "Simulated replay", 2 => "Live bench", 3 => "Recorded", 4 => "Field", _ => "Awaiting input"
    };
    if new_mode != this.mode || external_reset {
        this.mode = new_mode;
        this.decision = 0;
        this.grid.inspect = false;
        label_probe(if external_mode == 0 { "Awaiting input" } else { "Collecting a baseline" });
        if this.checking {
            this = finish(this, "INSUFFICIENT", "Insufficient data", "The probe source changed during the check.");
        }
        this.recent = [];
        this.recent_times = [];
        this.chart = ();
        this.waiting_for_baseline = true;
    }
    // The live marker belongs to the inspection. Do not compete with a bridge
    // that owns the probe inputs after a previous external replay.
    let trigger = event != this.event || (this.mark_watered && external_active && !this.local_source);
    this.event = event;
    this.mark_watered = false;
    if trigger && !this.checking {
        this.plan_active = false;
        this.after = [];
        this.started = this.clock;
        this.chart = ();
        if this.recent.len() < 3 || valid != 1.0 {
            this = finish(this, "INSUFFICIENT", "Insufficient data", "Collect three recent baseline readings and try again.");
        } else {
            this.grid.inspect = false;
            this.decision = 0;
            this.checking = true;
            this.baseline = mean(this.recent);
            print("SOIL_KING watered after sample UTC (Unix s) " + this.source_time);
            let low = this.recent[0];
            let high = low;
            for value in this.recent { low = min(low, value); high = max(high, value); }
            this.threshold = max(MIN_RISE, 2.0 * (high - low));
            if this.panel > 0 {
                let points = [];
                for i in 0..this.recent.len() { points.push([this.recent_times[i], this.recent[i]]); }
                this.chart = #{points:points, mark:this.clock, baseline:this.baseline,
                    goal:this.baseline + this.threshold};
            }
            label_probe("Checking response");
        }
    }
    if seq != this.sequence {
        this.sequence = seq;
        if valid == 1.0 && wetness >= 0.0 && wetness <= 1.0 {
            this.source_time = source_time;
            this.recent.push(wetness);
            this.recent_times.push(this.clock);
            if this.recent.len() > 3 { this.recent.remove(0); this.recent_times.remove(0); }
            if this.checking {
                this.after.push(wetness);
                if this.chart != () { this.chart = chart::append_sample(this.chart, this.clock, wetness); }
            }
        } else {
            let finished_trace = (mode == 1.0 || mode == 3.0) && (this.decision == 3 || this.decision == 4);
            if !finished_trace { this.recent = []; this.recent_times = []; }
            this.after = [];
        }
    }
    if this.checking && valid != 1.0 && this.chart != ()
            && this.chart.points[this.chart.points.len()-1][1] != () {
        this.chart.points.push([this.clock, ()]);
    }
    if this.checking && this.clock - this.started >= WINDOW_S {
        if valid != 1.0 || this.after.len() < 2 {
            this = finish(this, "INSUFFICIENT", "Insufficient data", "Probe 1 stopped updating or had too few samples. Check the feed.");
        } else {
            let last = this.after.len() - 1;
            let rise = (this.after[last] + this.after[last-1]) / 2.0 - this.baseline;
            this.change = rise;
            let evidence = "Change " + wetness_points(rise) + " points  |  Target " + wetness_points(this.threshold)
                         + "\nCalibrated probe scale (0–100)";
            print("SOIL_KING sample UTC (Unix s) " + this.source_time.to_int());
            if rise >= this.threshold {
                this = finish(this, "WETTING", "Expected wetting at Probe 1", evidence);
            } else {
                this = finish(this, "INSPECT", "Inspect the drip line at Probe 1", evidence);
            }
        }
    }
    this = update_controls(this);
}
