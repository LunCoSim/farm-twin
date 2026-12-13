// Display only. Colour is time since modeled arrival, never a probe measurement.
const ROOT = "/World/FieldGrid/";
const BANDS = 20;
const FRAMES = 60;
const PER_STAGE = 12;
const FRAMES_PER_BAND = 3;
const BAND_SECONDS = 0.10;

fn new_view() {
    #{options: [], selected: 0, previous: 0, limit: 0, band: 0, missed: false, inspect: false, playing: false, due: 0.0,
      satellite: false, plane: find_path("/World/SentinelMap"), published: ()}
}

fn stage(view) { if view.band <= 0 { 0 } else { 1 + (view.band-1)/PER_STAGE } }

fn targets() {
    let grids = [];
    for index in 0..3 {
        let root = ROOT + "Grid" + index;
        if find_path(root + "/Lines") <= 0 { break; }
        let bands = [];
        for n in 1..(BANDS+1) { bands.push(find_path(root + "/Wetting" + n)); }
        grids.push(#{inspect: find_path(root + "/Inspect"), lines: find_path(root + "/Lines"), bands: bands});
    }
    grids
}

fn choose(view, action, sizes) {
    view.limit = 0;
    if action == "soil_king.grid_toggle" {
        if view.selected < 0 { view.selected = view.previous; }
        else { view.previous = view.selected; view.selected = -1; }
    } else {
        let direction = if action == "soil_king.grid_finer" { -1 } else { 1 };
        let current = if view.selected < 0 { view.previous } else { view.selected };
        let best = current;
        for i in 0..sizes.len() {
            if sizes[i] == () || sizes[i] <= 0.0 { continue; }
            let delta = (sizes[i] - sizes[current]) * direction.to_float();
            if delta > 0.0 && (best == current || delta < (sizes[best] - sizes[current]).abs()) {
                best = i;
            }
        }
        if best == current { view.limit = direction; }
        view.selected = best;
    }
    view
}

fn resize_or_scrub(view, action, clock, allow) {
    view.selected = switch action {
        "soil_king.grid_default" => 0, "soil_king.grid_other" => 1,
        "soil_king.grid_hide" => -1, _ => view.selected
    };
    if action == "soil_king.satellite" {
        view.satellite = !view.satellite;
        if view.satellite { view.playing = false; }
    }
    if view.selected < 0 { view.playing = false; }
    if !allow { return view; }
    if action == "soil_king.animate" {
        if view.band >= FRAMES { view.band = 1; }
        view.playing = !view.playing;
        view.due = clock + BAND_SECONDS;
    }
    let step = switch action {
        "soil_king.frame1" => 1, "soil_king.frame2" => 2, "soil_king.frame3" => 3,
        "soil_king.frame4" => 4, "soil_king.frame5" => 5,
        "soil_king.earlier" => max(1, stage(view)-1), "soil_king.later" => min(5, stage(view)+1),
        _ => 0
    };
    if step > 0 {
        view.playing = false;
        view.band = step * PER_STAGE;
    }
    if step > 0 || action == "soil_king.animate" {
        view.satellite = false;
        if view.selected < 0 { view.selected = view.previous; }
    }
    view
}

fn reset(view) {
    view.band = 0;
    view.missed = false;
    view.limit = 0;
    view.playing = false;
    view.inspect = false;
    view
}

fn start(view, clock) {
    view.band = 1;
    view.playing = true;
    view.due = clock + BAND_SECONDS;
    view
}

fn visibility(entity, visible) {
    #{target: entity, writes: [#{property: "visibility", value: #{Bool: #{value: visible}}}]}
}

fn tint(entity, age) {
    let t = min(1.0, age.to_float() / 11.0);
    let color = [0.008, 0.74-0.63*t, 0.95-0.42*t];
    let batch = visibility(entity, true);
    let paint = #{LinearRgb: #{value: color}};
    batch.writes.push(#{property:"material.base_color",value:paint});
    batch.writes.push(#{property:"material.emissive",value:paint});
    batch
}

fn update(view, showing, clock) {
    if view.options.is_empty() {
        let choices = targets();
        if choices.len() < 2 { return view; }
        view.options = choices;
    }
    if view.playing && showing && clock >= view.due {
        let steps = 1 + ((clock - view.due) / BAND_SECONDS).floor().to_int();
        view.band = min(FRAMES,view.band+steps);
        view.playing = view.band < FRAMES;
        view.due += steps.to_float() * BAND_SECONDS;
    }
    let current = [view.selected, view.band, view.inspect, view.missed, showing, view.satellite];
    if current == view.published { return view; }
    let batches = [visibility(view.plane, showing && view.satellite)];
    for index in 0..view.options.len() {
        let option = view.options[index];
        let visible = showing && index == view.selected;
        batches.push(visibility(option.lines, visible));
        if option.inspect > 0 { batches.push(visibility(option.inspect, visible && !view.satellite && (view.inspect || view.missed))); }
        for band in 0..option.bands.len() {
            let target = option.bands[band];
            if target <= 0 { continue; }
            // Each mesh covers a 45 s arrival interval. Wait for its upper edge.
            let age = view.band - (band + 1) * FRAMES_PER_BAND;
            if visible && age >= 0 && !view.satellite {
                batches.push(tint(target,age));
            } else {
                batches.push(visibility(target,false));
            }
        }
    }
    let result = cmd("SetSceneView", #{batches: batches});
    if !result.ok { throw "Could not update the field overlay: " + result; }
    view.published = current;
    view
}
