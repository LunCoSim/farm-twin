// Shows the wind on its label and turns the weathervane on the barn to where it comes from.
// Display only.
const SENSOR = "/World/WindFeed";
const LABEL = "/World/WindLabel";
const ARROW = "/World/WindArrow";

fn simulation_dependencies(me, ctx) {
    let sensor = find_path(SENSOR);
    let label = find_path(LABEL);
    #{modelica_entities: [sensor], entity_reads: [sensor, label, find_path(ARROW)], entity_writes: [label, find_path(ARROW)],
      query_reads: [], required_inputs: []}
}

fn on_start(me, ctx) { this.shown = ""; this.state = ""; }

fn compass(degrees) { ["N","NE","E","SE","S","SW","W","NW"][((degrees + 22.5) / 45.0).to_int() % 8] }

// Turns the vane only. Editing the scene would blank every card for a
// frame while the views are rebuilt.
fn turn_arrow(from) {
    let half = -from * PI() / 360.0;
    set_world_rotation(find_path(ARROW), [0.0, sin(half), 0.0, cos(half)]);
}

fn on_tick(me, ctx) {
    let sensor = find_path(SENSOR);
    let label = find_path(LABEL);
    if sensor <= 0 || label <= 0 { return; }
    let speed = get(sensor, "wind_speed");
    let valid = get(sensor, "valid");
    let stamp = get(sensor, "source_time_s");
    let mode = get(sensor, "mode");
    if speed == () || valid == () || stamp == () || mode == () { return; }
    let from = get(sensor, "wind_from_deg");
    if from == () { return; }
    let speed_on = get(sensor, "speed_enabled");
    let direction_on = get(sensor, "direction_enabled");
    if speed_on == () || direction_on == () { return; }
    if direction_on > 0.5 { turn_arrow(from); }
    let hhmm = get(sensor, "data_hhmm");
    let source = switch mode.to_int() { 1 => "Simulated", 3 => "Weather service", 4 => "Field sensor", _ => "Wind sensor" };
    let note = if hhmm == () || hhmm < 0.0 { " (simulated direction)" } else { "" };
    let text = if stamp <= 0.0 { "WIND | Getting current wind" }
        else if valid != 1.0 { "WIND | No new data" }
        else { "WIND " + ((speed * 10.0).round() / 10.0) + " m/s from " + compass(from) + note + " | " + source };
    if speed_on < 0.5 {
        text = "WIND " + (if direction_on > 0.5 { "from " + compass(from) + note } else { "off" }) + " | Speed off";
    } else if direction_on < 0.5 && stamp > 0.0 && valid == 1.0 {
        text = "WIND " + ((speed * 10.0).round() / 10.0) + " m/s | " + source;
    }
    if text == this.shown { return; }
    this.shown = text;
    // Source and state changes are worth a log line; every new speed is not.
    let state = if valid == 1.0 { "live" } else if stamp > 0.0 { "stale" } else { "waiting" };
    if state != this.state { this.state = state; print("SOIL_KING " + text); }
    cmd("SetSceneView", #{batches: [#{target: label, writes: [
        #{property: "billboard.text", value: #{Text: #{value: text}}}
    ]}]});
}
