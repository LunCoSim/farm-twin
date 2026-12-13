// What the farm knows about each thing on it: live labels over the field, and a card for
// whatever is clicked in the 3D view. Read only: it never switches anything.
import "date_catalog" as catalog;

fn rotor() { "/World/Anemometer/Rotor" }
// The parts that glow while the card of that sensor is open.
fn parts(topic) {
    let of = #{wind: ["Anemometer/Mast", "Anemometer/Body", "Anemometer/Rotor/Hub", "Anemometer/Rotor/Cap",
            "Anemometer/Rotor/Arm0", "Anemometer/Rotor/Arm1", "Anemometer/Rotor/Arm2",
            "Anemometer/Rotor/Cup0", "Anemometer/Rotor/Cup1", "Anemometer/Rotor/Cup2",
            "WindMast/Pole", "WindArrow/Shaft", "WindArrow/Head", "WindArrow/Fin", "WindArrow/Hub"],
        rain_light: ["RainGauge/Mast", "RainGauge/Base", "RainGauge/Body", "RainGauge/Collar", "RainGauge/Dome"]};
    if topic in of { of[topic].map(|p| "/World/" + p) } else { [] }
}
fn all_parts() { parts("wind") + parts("rain_light") }
fn labels() { ["/World/SatelliteLabel",
    "/World/BlockALabel", "/World/BlockBLabel", "/World/StoreLabel", "/World/WaterLabel",
    "/World/ProbeLabel"] }
// Field frame: the same one FieldFrame in scripts/farm_scene.py derives from the field boundary.
fn ring() { [[-0.53, -96.0], [-8.29, -26.02], [-19.79, -27.0], [-26.37, 17.83], [-57.05, 14.83], [-88.12, 238.39], [49.53, 242.89], [78.96, -92.9]] }
fn block_split_z() { 95.0 }   // Block A is the north part of the field, Block B the south part
fn soil() { "Clay 37.8 % · silt 43.5 % · sand 18.7 %" }

fn simulation_dependencies(me, ctx) {
    let reads = [];
    let writes = [];
    for path in ["/World/WindFeed", "/World/SensorFeed", "/World/ProbeFeed", rotor()] + all_parts() + labels() {
        let id = find_path(path);
        if id > 0 { reads.push(id); }
    }
    for path in [rotor()] + all_parts() + labels() { let id = find_path(path); if id > 0 { writes.push(id); } }
    let feeds = [];
    for path in ["/World/WindFeed", "/World/SensorFeed", "/World/ProbeFeed"] { let id = find_path(path); if id > 0 { feeds.push(id); } }
    #{modelica_entities: feeds, entity_reads: reads, entity_writes: writes, query_reads: [], required_inputs: []}
}

fn on_start(me, ctx) {
    this.db = ();
    this.topic = "";
    this.spot = [0.0, 0.0];
    this.lit = "";
    this.shown = #{};
    this.angle = 0.0;
    this.clock = 0.0;
    this.reload = -1.0;
    subscribe("scene.pointer");
    subscribe("twin.data");
    subscribe("runtime.ui.action");
    cmd("LoadTwinData", #{name: "farm-log"});
}

// ---------------------------------------------------------------- readings
fn one(x) { "" + ((x * 10.0).round() / 10.0) }

fn value(path, port) {
    let id = find_path(path);
    if id <= 0 { return (); }
    get(id, port)
}

fn live(path, flag) { let v = this.value(path, flag); v != () && v > 0.5 }

fn compass(d) { ["N","NE","E","SE","S","SW","W","NW"][((d + 22.5) / 45.0).to_int() % 8] }

fn wind_text() {
    let from = if this.live("/World/WindFeed", "direction_enabled") { " from " + this.compass(this.value("/World/WindFeed", "wind_from_deg")) } else { "" };
    if !this.live("/World/WindFeed", "speed_enabled") { return "Speed off" + if from == "" { "" } else { "," + from }; }
    if !this.live("/World/WindFeed", "valid") { return "Not connected"; }
    this.one(this.value("/World/WindFeed", "wind_speed")) + " m/s" + from
}
// Marks a reading that comes from the stand-in model, not from a sensor.
fn sim_mark(port) {
    let v = this.value("/World/SensorFeed", port);
    if v != () && v > 1.5 { " (Open-Meteo)" } else if v != () && v > 0.5 { " (simulated)" } else { "" }
}
fn lux_text() { if this.live("/World/SensorFeed", "rain_valid") { "" + this.value("/World/SensorFeed", "lux_out").to_int() + " lux" + this.sim_mark("rain_sim_out") } else { "Not connected" } }
fn rain_text() { if this.live("/World/SensorFeed", "rain_valid") { this.one(this.value("/World/SensorFeed", "rain_mm_out")) + " mm" + this.sim_mark("rain_sim_out") } else { "Not connected" } }
fn moisture_text() {
    if !this.live("/World/SensorFeed", "soil_valid") { return "Not connected"; }
    this.one(this.value("/World/SensorFeed", "moist1_out")) + " · " + this.one(this.value("/World/SensorFeed", "moist2_out"))
        + " · " + this.one(this.value("/World/SensorFeed", "moist3_out")) + " %" + this.sim_mark("soil_sim_out")
}
fn forecast(port, unit) {
    if !this.live("/World/SensorFeed", "sky_valid_out") { return "Offline"; }
    this.one(this.value("/World/SensorFeed", port)) + unit
}

fn pass() { catalog::dates()[catalog::default_index()] }
fn pass_day() { let d = this.pass().day; "" + (d % 100) + "." + ((d / 100) % 100) + "." + (d / 10000) }
fn two_places(x) { "" + ((x * 100.0).round() / 100.0) }

// ---------------------------------------------------------------- farm records
fn plot(name) {
    if this.db == () { return (); }
    for p in this.db.plots { if p.name == name { return p; } }
    ()
}
fn crop_name(id) { for c in this.db.crops { if c.id == id { return c.name; } } "" }
fn total(plot_id, kind) {
    let sum = 0.0;
    for e in this.db.entries { if e.plot_id == plot_id && e.kind == kind { sum += e.amount; } }
    sum
}
fn last(plot_id, kind) {
    let found = ();
    for e in this.db.entries { if e.plot_id == plot_id && e.kind == kind && (found == () || e.date > found.date) { found = e; } }
    found
}
fn stock(product) {
    let sum = 0.0;
    for r in this.db.receipts { if r.product == product.id { sum += r.qty; } }
    for e in this.db.entries { if e.product_id == product.id { sum -= e.amount; } }
    this.one(sum) + " " + product.unit
}

// ---------------------------------------------------------------- cards
fn card(title, sub, rows, note, open, place) {
    let c = #{key: title, title: title, sub: sub, note: note, open: open, place: place,
        opend: if open == "" { "none" } else { "flex" }};
    for i in 0..8 {
        let filled = i < rows.len();
        c["l" + i] = if filled { rows[i][0] } else { "" };
        c["v" + i] = if filled { rows[i][1] } else { "" };
        c["d" + i] = if filled { "flex" } else { "none" };
    }
    c
}

fn block_card(name) {
    let p = this.plot(name);
    if p == () {
        return this.card(name, "No farm records yet", [["NDVI " + this.pass_day(), this.two_places(this.pass().ndvi_field)], ["Soil", soil()]],
            "Add the block in Farm setup to track its work.", "Open farm setup", "twin/setup");
    }
    let spray = this.last(p.id, "Spray");
    let rows = [["Crop", this.crop_name(p.crop)], ["Area", "" + p.area + " ha"],
        ["Last spray", if spray == () { "None recorded" } else { spray.date + " · " + spray.product }],
        ["Water recorded", this.one(this.total(p.id, "Water")) + " mm"],
        ["Harvest recorded", this.one(this.total(p.id, "Harvest")) + " kg"],
        ["Field NDVI " + this.pass_day(), this.two_places(this.pass().ndvi_field)], ["Soil (model)", "Clay 37.8 %"]];
    this.card(name, "From your farm records", rows, "", "Open farm log", "twin/log")
}

fn build() {
    let d = this.pass();
    let topic = this.topic;
    if topic == "wind" {
        return this.card("Anemometer", "Wind speed sensor on the barn", [["Wind now", this.wind_text()],
            ["Forecast wind", this.forecast("sky_wind_out", " m/s")], ["Direction", if this.live("/World/SensorFeed", "sky_valid_out") { "Weather service" } else { "Simulated" }]],
            "Cups spin with the measured speed. RS485 Modbus, read only.", "Open sensor graphs", "twin/sensors");
    }
    // Rain and light come from one device, so clicking it shows both.
    if topic == "rain_light" {
        return [this.card("Rain gauge", "Rain and light device on the barn", [["Gauge total", this.rain_text()],
                ["Forecast rain", this.forecast("sky_rain_out", " mm")], ["7 days before " + this.pass_day(), "" + d.rain_7d_mm + " mm"],
                ["Evaporation same week", "" + d.et0_7d_mm + " mm"]], "", "Open the season", "twin/datasets"),
            this.card("Light sensor", "The dome on the same device", [["Light now", this.lux_text()],
                ["Forecast sunlight", this.forecast("sky_wm2_out", " W/m²")], ["Forecast cloud", this.forecast("sky_cloud_out", " %")]],
                "Forecast: Open-Meteo (CC BY 4.0).", "Open sensor graphs", "twin/sensors")];
    }
    if topic == "probe1" {
        return this.card("Soil probe 1", "Three depths, in the drip rows", [["Moisture", this.moisture_text()],
            ["Temperature", if this.live("/World/SensorFeed", "soil_valid") { this.one(this.value("/World/SensorFeed", "temp1_out")) + " °C" } else { "Not connected" }],
            ["Conductivity", if this.live("/World/SensorFeed", "soil_valid") { "" + this.value("/World/SensorFeed", "ec1_out").to_int() + " µS/cm" } else { "Not connected" }],
            ["NDVI at this pixel", this.two_places(d.ndvi_pin)], ["Image date", this.pass_day()], ["Soil", soil()]],
            "", "Open sensor graphs", "twin/sensors");
    }
    if topic == "probe2" {
        return this.card("Soil probe 2", "Planned position, north end", [["Readings", "No probe here yet"], ["Soil", soil()],
            ["Field NDVI " + this.pass_day(), this.two_places(d.ndvi_field)]], "", "", "");
    }
    if topic == "store" {
        let rows = [];
        if this.db != () { for p in this.db.products { if rows.len() < 8 { rows.push([p.name, this.stock(p)]); } } }
        if rows.len() == 0 { rows.push(["Products", "None recorded"]); }
        return this.card("Warehouse", "Pesticides and fertilisers in stock", rows, "From your deliveries and sprays.", "Open warehouse", "twin/store");
    }
    if topic == "water" {
        let water = 0.0;
        if this.db != () { for e in this.db.entries { if e.kind == "Water" { water += e.amount; } } }
        return this.card("Pump station and tank", "Feeds the drip lines", [["Water recorded", this.one(water) + " mm"],
            ["Rain, 7 days before image", "" + d.rain_7d_mm + " mm"], ["Evaporation, same days", "" + d.et0_7d_mm + " mm"],
            ["Probe moisture", this.moisture_text()]], "Nothing is pumped or switched from here.", "Open farm log", "twin/log");
    }
    if topic == "blockA" { return this.block_card("Block A"); }
    if topic == "blockB" { return this.block_card("Block B"); }
    if topic == "satellite" || topic == "soil" {
        return this.card("Field from space and soil maps", "Sentinel-2, " + this.pass_day(), [["Field NDVI (median)", this.two_places(d.ndvi_field)],
            ["NDVI at probe 1", this.two_places(d.ndvi_pin)], ["Highest temperature", "" + d.tmax_c + " °C"],
            ["Rain, 7 days", "" + d.rain_7d_mm + " mm"], ["Clay", "37.8 % (4.8–83 %)"], ["Silt", "43.5 %"], ["Sand", "18.7 %"]],
            "Soil: SoilGrids, 250 m grid.", "Open the season", "twin/datasets");
    }
    ()
}

fn show_card() {
    let c = if this.topic == "" { () } else { this.build() };
    let items = if c == () { [] } else if type_of(c) == "array" { c } else { [c] };
    let stamp = "" + items;
    if stamp == this.shown.card { return; }
    let done = cmd("SetRuntimeUiDataSource", #{namespace: "farm-info", source: "card", items: items});
    if done.ok == true { this.shown.card = stamp; }
}

// ---------------------------------------------------------------- labels over the field
fn label(path, text) {
    if this.shown[path] == text { return; }
    let id = find_path(path);
    if id <= 0 { return; }
    cmd("SetSceneView", #{batches: [#{target: id, writes: [#{property: "billboard.text", value: #{Text: #{value: text}}}]}]});
    this.shown[path] = text;
}

fn block_label(name) {
    let p = this.plot(name);
    if p == () { return name.to_upper(); }
    name.to_upper() + " | " + this.crop_name(p.crop) + " " + p.area + " ha"
}

fn refresh_labels() {
    let d = this.pass();
    if this.live("/World/SensorFeed", "soil_valid") { this.label("/World/ProbeLabel", "PROBE 1 | " + this.moisture_text()); }
    this.label("/World/SatelliteLabel", "SATELLITE | NDVI " + this.two_places(d.ndvi_field) + " · clay 38 %");
    this.label("/World/BlockALabel", this.block_label("Block A"));
    this.label("/World/BlockBLabel", this.block_label("Block B"));
    let products = if this.db == () { 0 } else { this.db.products.len() };
    this.label("/World/StoreLabel", "WAREHOUSE | " + products + " products");
    this.label("/World/WaterLabel", "PUMP");
}

// ---------------------------------------------------------------- clicks
fn near(x, z, ax, az, r) { (x - ax) * (x - ax) + (z - az) * (z - az) < r * r }

fn in_field(x, z) {
    let inside = false;
    let j = ring().len() - 1;
    for i in 0..ring().len() {
        let a = ring()[i];
        let b = ring()[j];
        if (a[1] > z) != (b[1] > z) && x < (b[0] - a[0]) * (z - a[1]) / (b[1] - a[1]) + a[0] { inside = !inside; }
        j = i;
    }
    inside
}

fn topic_at(path, x, z) {
    if path.contains("/World/Tractor") || path.contains("/World/Drone") { return ""; }
    if path.contains("/World/Anemometer") || path.contains("/World/WindArrow") || path.contains("/World/WindMast") || path.contains("/World/WeatherBox") { return "wind"; }
    if path.contains("/World/RainGauge") { return "rain_light"; }
    if this.near(x, z, 27.5, 76.25, 7.0) { return "probe1"; }
    if this.near(x, z, 50.0, -75.0, 7.0) { return "probe2"; }
    if this.near(x, z, -23.0, -74.0, 16.0) || this.near(x, z, -38.0, -76.0, 9.0) { return "store"; }
    if this.near(x, z, 83.2, -105.5, 6.0) { return "water"; }
    if this.in_field(x, z) { return if z < block_split_z() { "blockA" } else { "blockB" }; }
    ""
}

fn glow(topic, value) {
    let batches = [];
    for path in parts(topic) {
        let id = find_path(path);
        if id > 0 { batches.push(#{target: id, writes: [#{property: "material.emissive", value: value}]}); }
    }
    if batches.len() == 0 { return; }
    let done = cmd("SetSceneView", #{batches: batches});
    if !done.ok { print(`Highlight: ${done}`); }
}

fn highlight() {
    if this.lit == this.topic { return; }
    this.glow(this.lit, "Clear");
    this.glow(this.topic, #{LinearRgb: #{value: [24.0, 7.0, 0.0]}});
    this.lit = this.topic;
}

fn clicked(context) {
    if context.button != "primary" || context.hit_path == () { return; }
    let p = context.world_position;
    if p == () { p = context.render_position; }
    if p == () { return; }
    let x = p.values[0];
    let z = p.values[2];
    this.topic = this.topic_at(context.hit_path, x, z);
    this.highlight();
    this.show_card();
}

fn on_event(me, evt, ctx) {
    let v = evt.value;
    if type_of(v) != "map" { return; }
    if v.action != () {
        if v.action == "info.close" {
            this.topic = "";
            this.highlight();
            this.show_card();
        } else if v.action == "farm.open" {
            this.topic = "";
            this.highlight();
            this.show_card();
        } else if v.action.starts_with("farm.") {
            this.reload = 1.5;   // the log saves first, then the card shows the new figures
        }
        return;
    }
    if v.name == "farm-log" && v.found != () {
        if v.found && v.data.entries != () { this.db = v.data; }
        return;
    }
    if v.button != () { this.clicked(v); }
}

fn on_tick(me, ctx) {
    // The anemometer cups turn with the measured wind.
    if this.live("/World/WindFeed", "valid") {
        let speed = this.value("/World/WindFeed", "wind_speed");
        if speed > 0.05 {
            this.angle = (this.angle + dt() * speed * 1.6) % (2.0 * PI());
            let rotor = find_path(rotor());
            if rotor > 0 { set_world_rotation(rotor, [0.0, sin(this.angle / 2.0), 0.0, cos(this.angle / 2.0)]); }
        }
    }
    if this.reload > 0.0 {
        this.reload -= dt();
        if this.reload <= 0.0 { cmd("LoadTwinData", #{name: "farm-log"}); }
    }
    this.clock += dt();
    if this.clock < 0.5 { return; }
    this.clock = 0.0;
    this.refresh_labels();
    this.show_card();
}
