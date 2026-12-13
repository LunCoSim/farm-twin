// Choose which day the Twin shows: the satellite layer and its weather, and the sun for that instant.
// The data is prepared ahead by scripts/prepare_dates.py; nothing is downloaded here.
// The sun itself is LunCoSim's celestial sun. This only sets its clock and reads back where it points.
import "date_catalog" as catalog;

const TEXTURE = "/World/Looks/SentinelNDVI/Pixels";
const HOUR_JD = 1.0 / 24.0;
const SKY = "/World/Sky";
// The field on Google's satellite imagery, at the anchor of scene.usda, to compare with the Twin.
const OSM_URL = "https://www.openstreetmap.org/#map=15/45.366805/19.817882";
const GMAPS_URL = "https://www.google.com/maps/@?api=1&map_action=map&center=45.366805,19.817882&zoom=17&basemap=satellite";
const MAP_URL = "https://www.google.com/maps/place/45.366805,19.817882/@45.366805,19.817882,500m/data=!3m1!1e3";
const SKY_FILL = 32000.0;   // daylight value authored by scripts/author_scene.py
const NIGHT_SHARE = 0.15;  // enough to still make out the field

fn simulation_dependencies(me, ctx) {
    let sun = find_path("/World/Sun");
    let panel = find_path("/World/FarmPanel");
    let reads = [];
    let writes = [];
    if sun > 0 { reads.push(sun); }
    if panel > 0 { reads.push(panel); writes.push(panel); }
    #{modelica_entities: writes, entity_reads: reads, entity_writes: writes,
      query_reads: ["QueryUsdPrim"], required_inputs: []}
}

fn on_start(me, ctx) {
    this.dates = catalog::dates();
    this.index = catalog::default_index();
    this.enabled = false;
    this.pending = false;
    this.published = ();
    this.sky = 1.0;
    subscribe("runtime.ui.action");
}

fn jd_of(unix_s) { unix_s.to_float() / 86400.0 + 2440587.5 + 69.184 / 86400.0 }

// Serbia keeps UTC+2 between the last Sundays of March and October 2026, otherwise UTC+1.
fn utc_offset(day) { if day >= 20260329 && day < 20261025 { 2 } else { 1 } }

fn on_event(me, evt, ctx) {
    let action = evt.value.action;
    if action == () { return; }
    if action == "soil_king.map" { cmd("OpenWebPage", #{url: MAP_URL}); return; }
    if action == "soil_king.osm" { cmd("OpenWebPage", #{url: OSM_URL}); return; }
    if action == "soil_king.gmaps" { cmd("OpenWebPage", #{url: GMAPS_URL}); return; }
    if !this.enabled { return; }
    let count = this.dates.len();
    if action == "soil_king.date_prev" && this.index > 0 { this.index -= 1; this.pending = true; }
    if action == "soil_king.date_next" && this.index < count - 1 { this.index += 1; this.pending = true; }
    if action == "soil_king.hour_prev" || action == "soil_king.hour_next" {
        let now = clock_snapshot().celestial_epoch_jd;
        if now != () {
            let step = if action == "soil_king.hour_next" { HOUR_JD } else { -HOUR_JD };
            cmd("SetCelestialClock", #{epoch_jd: now + step});
        }
    }
}

// A view-only edit: it changes what is drawn and is never saved into the scene.
fn redraw(path, name, type_name, value) {
    let prim = query("QueryUsdPrim", #{path: path});
    let applied = cmd("ApplyUsdTransientOps", #{doc_id: prim.doc_id, label: "Field date", ops: [
        #{SetAttribute: #{edit_target: "@view@", path: path, name: name, type_name: type_name, value: value}}
    ]});
    if applied.ok != true { throw "Could not update " + path + ": " + applied.error; }
}

fn show(entry) {
    redraw(TEXTURE, "inputs:file", "asset", "@" + entry.image + "@");
    cmd("SetCelestialClock", #{epoch_jd: jd_of(entry.unix_s)});
}

// A directional light shines along its local -Z, so +Z points at the sun. Scene axes: +X east, +Y up, -Z north.
fn sun_angles() {
    let sun = find_path("/World/Sun");
    if sun <= 0 { return (); }
    let q = get(sun, "Transform.rotation");
    if q == () { return (); }
    let x = q[0]; let y = q[1]; let z = q[2]; let w = q[3];
    let east = 2.0 * (x * z + w * y);
    let up = 2.0 * (y * z - w * x);
    let south = 1.0 - 2.0 * (x * x + y * y);
    let azimuth = atan(east, -south).to_degrees();
    if azimuth < 0.0 { azimuth += 360.0; }
    #{elevation: asin(max(-1.0, min(1.0, up))).to_degrees(), azimuth: azimuth}
}

fn on_tick(me, ctx) {
    let panel = find_path("/World/FarmPanel");
    if panel <= 0 { return; }
    // The author enables date controls only when the catalogue belongs to this field and pin.
    let prepared = get(panel, "prepared_dates");
    this.enabled = prepared != () && prepared > 0.0 && prepared.to_int() == this.dates.len();
    if !this.enabled { return; }
    let entry = this.dates[this.index];
    if this.pending {
        show(entry);
        this.pending = false;
    }
    let jd = clock_snapshot().celestial_epoch_jd;
    let angles = sun_angles();
    if jd == () || angles == () { return; }
    // The sky fill is a constant light, so fade it through twilight (sun from +10 to -6 degrees).
    let share = max(NIGHT_SHARE, min(1.0, (angles.elevation + 6.0) / 16.0));
    share = (share * 20.0).round() / 20.0;
    if share < NIGHT_SHARE { share = NIGHT_SHARE; }
    if share != this.sky {
        redraw(SKY, "inputs:intensity", "float", (SKY_FILL * share).to_string());
        this.sky = share;
    }
    let unix = (jd - 2440587.5) * 86400.0 - 69.184 + utc_offset(entry.day) * 3600.0;
    let minute = ((unix % 86400.0) / 60.0).to_int();
    let current = [this.index, minute, angles.elevation.round(), angles.azimuth.round()];
    if current == this.published { return; }
    let soil = catalog::soil();
    let values = #{
        image_day: entry.day, ndvi_pin: entry.ndvi_pin, ndvi_field: entry.ndvi_field,
        rain_7d: entry.rain_7d_mm, et0_7d: entry.et0_7d_mm, tmax: entry.tmax_c,
        date_pos: this.index + 1, date_count: this.dates.len(),
        local_minute: minute, sun_elevation: angles.elevation, sun_azimuth: angles.azimuth,
        sand: soil.sand, silt: soil.silt
    };
    let writes = [];
    for name in values.keys() {
        writes.push([name, values[name].to_float()]);
    }
    let result = cmd("SetPorts", #{target: panel, writes: writes});
    if result.ok == false { throw "Could not update the date panel: " + result.error; }
    this.published = current;
}
