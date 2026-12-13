// Reads the Renke RS485 sensors and the sky over the field, with no process outside
// LunCoSim. The engine polls every USB serial port (read-only Modbus) and fetches the
// weather model; this script decides what each reading means and feeds the Twin.
const WIND = "/World/WindFeed";
const BOARD = "/World/SensorFeed";
const PROBE = "/World/ProbeFeed";
const SIM = "/World/SensorSim";

// Every adapter runs a sensor at 4800 baud, address 1, ten holding registers from 0.
const LINE = #{prefix: "/dev/ttyUSB", baud: 4800, address: 1, start: 0, count: 10};
// Where scene.usda anchors the field.
const LAT = 45.366805;
const LON = 19.817882;
// One pour on 12 Dec 2026: 200 mL into a 6 cm funnel is 70.7 mm, the gauge counted 61.9 mm.
const RAIN_FACTOR = 1.142;
const PROBE_LAYER = 1;   // which soil layer drives the watering probe, 1 is the top
const MODE_SIMULATED = 1.0;
const MODE_BENCH = 2.0;
const SKY_MAX_AGE = 1800.0;
const MODE_WEATHER = 3.0;
const SENSOR_GRACE = 8.0;  // seconds at start in which a plugged-in wind sensor may still answer
const SENSOR_QUIET = 3.0;  // seconds without a wind reading before the weather service stands in

// Helpers that keep state are called as `this.helper()`.
fn simulation_dependencies(me, ctx) {
    let feeds = [find_path(WIND), find_path(BOARD), find_path(PROBE), find_path(SIM)];
    #{modelica_entities: feeds, entity_reads: feeds, entity_writes: feeds,
      query_reads: [], required_inputs: []}
}

fn on_start(me, ctx) {
    this.kinds = #{};      // what was identified on each port
    this.seen = #{};       // receipt time of the last sample used from each port
    this.sky_time = 0.0;
    this.sky_speed = 0.0;
    this.anemometer_time = 0.0;
    this.first_time = 0.0;    // when the first snapshot of the USB line arrived
    this.soil_time = 0.0;
    this.rain_time = 0.0;
    this.simulate = true;     // the dashboard switch
    this.online = #{};        // the weather service's values for the field
    this.sky_direction = 0.0;
    // Chosen source of each sensor: auto, sensor, online or simulated.
    this.source = #{wind: "auto", soil: "auto", rain: "auto"};
    this.menu = "";
    this.simulating = #{soil: false, rain: false};
    this.speed_on = true;     // wind switches, independent of each other
    this.direction_on = true;
    subscribe("runtime.ui.action");
    this.frames = 0;
    this.line = "unknown"; // the probe line: unknown, opening, open
    subscribe("modbus.snapshot");
    subscribe("fetch.json");
    subscribe("twin.data");
    cmd("LoadTwinData", #{name: "weather-sync"});   // when the weather last arrived, from earlier runs
    this.probe_time = 0.0;
    this.alerted = ();
    this.period_ms = 0;
    this.watch();
    cmd("WatchJson", #{id: "sky", every_s: 600,
        url: "https://api.open-meteo.com/v1/forecast?latitude=" + LAT + "&longitude=" + LON
            + "&timezone=Europe%2FBelgrade&wind_speed_unit=ms"
            + "&current=shortwave_radiation,is_day,cloud_cover,wind_speed_10m,wind_direction_10m,precipitation"
            + ",soil_temperature_0cm,soil_temperature_6cm,soil_temperature_18cm,soil_moisture_0_to_1cm,soil_moisture_3_to_9cm,soil_moisture_9_to_27cm"
            + "&daily=precipitation_sum&forecast_days=1"});
}

// Registers 4 and 7 hold soil temperatures; register 9 reads 259 on the rain and light gauge.
fn identify(regs) {
    if regs[9] == 259 { "rain" } else if regs[4] != 0 && regs[7] != 0 { "soil" } else { "wind" }
}

fn signed(value) { if value >= 32768 { value - 65536 } else { value } }

fn write(path, values) {
    let target = find_path(path);
    if target <= 0 || values.keys().len() == 0 { return; }
    let writes = [];
    for name in values.keys() { writes.push([name, values[name].to_float()]); }
    let result = cmd("SetPorts", #{target: target, writes: writes});
    if result.ok == false { debug("SOIL_KING " + path + " rejected a sample: " + result); }
}

// The probe accepts numbered frames of one line. A line left over from earlier is
// closed and a new one opened before the first frame.
fn probe_frame(raw, stamp) {
    let probe = find_path(PROBE);
    if probe <= 0 { return; }
    let seen = get(probe, "frames_seen");
    if seen == () { return; }
    if this.line == "unknown" {
        if seen > 0.0 {
            write(PROBE, #{feed_mode: 0, line_id: get(probe, "line_id") + 1.0, line_frames: 0});
            this.line = "opening";
            return;
        }
        this.line = "open";
    }
    if this.line == "opening" {
        if seen != 0.0 { return; }
        this.line = "open";
    }
    this.frames += 1;
    write(PROBE, #{frame_counts: raw, line_frames: this.frames, frame_readable: 1,
        frame_time_s: stamp, feed_mode: MODE_BENCH});
}

fn alerts(ports) {
    let items = [];
    let blocked = [];
    let found = [];
    let failing = 0;
    for p in ports {
        if this.kinds.contains(p.port) && p.error == "" { found.push(this.kinds[p.port]); }
        if p.error == "no permission" { blocked.push(p.port); failing += 1; }
        else if p.error != "" {
            failing += 1;
            items.push(#{key: p.port, title: p.port + ": " + p.error,
                fix: "Check the sensor's power and A/B wires"});
        }
    }
    if blocked.len() > 0 {
        let list = "";
        for port in blocked { list += " " + port; }
        items.push(#{key: "permission", title: "No permission to read " + blocked.len() + " USB port(s)",
            fix: "sudo setfacl -m u:$USER:rw" + list});
    }
    let missing = [];
    for sensor in [["soil", "soil probe"], ["wind", "wind sensor"], ["rain", "rain and light sensor"]] {
        if !found.contains(sensor[0]) { missing.push(sensor[1]); }
    }
    // A failing port may be one of the missing sensors; report only what that cannot explain.
    if missing.len() > failing {
        let names = missing[0];
        for i in 1..missing.len() { names += ", " + missing[i]; }
        items.push(#{key: "missing", title: "Not found: " + names, fix: "Plug in its USB adapter"});
    }
    items
}

// The poll period is inputs:poll_period_s on the sensor board; changing it
// restarts the reader. At 4800 baud one reading takes about 0.07 s on the wire,
// so a shorter period means back-to-back polling.
fn watch() {
    let seconds = get(find_path(BOARD), "poll_period_s");
    if seconds == () || seconds <= 0.0 { seconds = 0.05; }
    let period_ms = (seconds * 1000.0).round().to_int();
    if period_ms == this.period_ms { return; }
    let request = LINE;
    request.period_ms = period_ms;
    if cmd("WatchModbus", request).ok == true { this.period_ms = period_ms; }
}

fn on_snapshot(value) {
    this.watch();
    let board = #{link_time_s: value.time_s};
    for p in value.ports {
        if p.registers.len() != LINE.count { continue; }
        // A sample already used must not look fresh again.
        if this.seen.contains(p.port) && this.seen[p.port] == p.time_s { continue; }
        this.seen[p.port] = p.time_s;
        let regs = p.registers;
        if !this.kinds.contains(p.port) { this.kinds[p.port] = identify(regs); }
        switch this.kinds[p.port] {
            "wind" => {
                if p.error == "" {
                    // A sensor that has just been plugged in takes over again.
                    if p.time_s - this.anemometer_time > SENSOR_QUIET { this.source.wind = "auto"; }
                    this.anemometer_time = p.time_s;
                    if this.source.wind == "auto" || this.source.wind == "sensor" {
                        write(WIND, #{speed_ms: regs[0] / 10.0, frame_time_s: p.time_s, feed_mode: MODE_BENCH});
                    }
                }
            }
            "rain" => {
                if p.time_s - this.rain_time > SENSOR_QUIET { this.source.rain = "auto"; }
                this.rain_time = p.time_s;
                board.rain_time_s = p.time_s;
                board.rain_mm = (regs[0] / 10.0 * RAIN_FACTOR * 100.0).round() / 100.0;
                board.lux = regs[2] * 65536 + regs[3];
            }
            _ => {
                if p.time_s - this.soil_time > SENSOR_QUIET { this.source.soil = "auto"; }
                this.soil_time = p.time_s;
                board.soil_time_s = p.time_s;
                for i in 0..3 {
                    board["moist" + (i + 1)] = regs[3 * i] / 10.0;
                    board["temp" + (i + 1)] = signed(regs[3 * i + 1]) / 10.0;
                    board["ec" + (i + 1)] = regs[3 * i + 2];
                }
                // At most ten frames a second into the probe model.
                if p.time_s - this.probe_time >= 0.1 {
                    this.probe_time = p.time_s;
                    this.probe_frame(regs[3 * (PROBE_LAYER - 1)], p.time_s);
                }
            }
        }
    }
    // Ports that went away are identified again when they return.
    let present = [];
    for p in value.ports { present.push(p.port); }
    for port in this.kinds.keys() {
        if !present.contains(port) { this.kinds.remove(port); this.seen.remove(port); }
    }
    if value.time_s - this.sky_time > SKY_MAX_AGE { board.sky_valid = 0; }
    board = this.stand_in(value.time_s, board);
    write(WIND, #{speed_on: if this.speed_on { 1 } else { 0 }, direction_on: if this.direction_on { 1 } else { 0 }});
    write(BOARD, board);
    // Refused until the dashboard surface exists; the next snapshot retries.
    let items = this.alerts(value.ports);
    let text = items.to_string();
    if text != this.alerted {
        let shown = cmd("SetRuntimeUiDataSource", #{namespace: "sensor-board", source: "alerts", items: items});
        if shown.ok == true { this.alerted = text; }
    }
}

// Which source answers now: "sensor", "online", "simulated" or "" for none.
fn pick(choice, plugged, online) {
    if choice == "sensor" { return "sensor"; }
    if choice == "online" { return if online { "online" } else { "" }; }
    if choice == "simulated" { return "simulated"; }
    if plugged { "sensor" } else if online { "online" } else if this.simulate { "simulated" } else { "" }
}

fn choice_code(choice) { switch choice { "sensor" => 1, "online" => 2, "simulated" => 3, _ => 0 } }

// Fills in every value that does not come from a plugged-in sensor: the weather service's, or the
// Modelica stand-ins' (FieldSensorSim.mo). soil_sim and rain_sim: 1 simulated, 2 weather service.
fn stand_in(now, board) {
    board.sim_on = if this.simulate { 1 } else { 0 };
    board.menu = this.menu_code(this.menu);
    board.wind_choice = this.choice_code(this.source.wind);
    board.soil_choice = this.choice_code(this.source.soil);
    board.rain_choice = this.choice_code(this.source.rain);
    let sim = find_path(SIM);
    if sim <= 0 { return board; }
    let feed = find_path(BOARD);
    let sky_fresh = now - this.sky_time <= SKY_MAX_AGE;
    // Serbian winter time, one hour ahead of UTC.
    write(SIM, #{clock_s: (now + 3600.0) % 86400.0, sunlight_wm2: if sky_fresh { get(feed, "sky_wm2") } else { -1 }});
    if get(sim, "moist1") == () { return board; }

    // Nothing stands in at start until the sensor has had time to answer.
    if this.first_time == 0.0 { this.first_time = now; }
    let waiting = this.source.wind == "auto" && this.anemometer_time == 0.0 && now - this.first_time < SENSOR_GRACE;
    let wind = if waiting { "" } else { this.pick(this.source.wind, now - this.anemometer_time <= SENSOR_QUIET, sky_fresh) };
    if wind == "online" { write(WIND, #{speed_ms: this.sky_speed, frame_time_s: now, feed_mode: MODE_WEATHER}); }
    if wind == "simulated" { write(WIND, #{speed_ms: get(sim, "wind_speed"), frame_time_s: now, feed_mode: MODE_SIMULATED}); }
    // No sensor measures direction: the weather service's, or the simulated vane.
    write(WIND, #{direction_mean_deg: if wind == "simulated" { 0 } else { this.sky_direction }});

    let online = sky_fresh && this.online.len() > 0;
    let soil = this.pick(this.source.soil, now - this.soil_time <= SENSOR_QUIET, online);
    if soil == "online" || soil == "simulated" {
        board.soil_time_s = now;
        for name in ["moist1", "moist2", "moist3", "temp1", "temp2", "temp3"] {
            board[name] = if soil == "online" { this.online[name] } else { get(sim, name) };
        }
        // No service reports conductivity, so it is simulated or left empty.
        for name in ["ec1", "ec2", "ec3"] {
            board[name] = if soil == "simulated" || this.simulate { get(sim, name) } else { -1 };
        }
    } else if soil == "" || (this.simulating.soil && now - this.soil_time > SENSOR_QUIET) {
        board.soil_time_s = 0;
    }
    let rain = this.pick(this.source.rain, now - this.rain_time <= SENSOR_QUIET, online);
    if rain == "online" || rain == "simulated" {
        board.rain_time_s = now;
        board.rain_mm = if rain == "online" { this.online.rain_mm } else { get(sim, "rain_mm") };
        board.lux = if rain == "online" { this.online.lux } else { get(sim, "lux") };
    } else if rain == "" || (this.simulating.rain && now - this.rain_time > SENSOR_QUIET) {
        board.rain_time_s = 0;
    }
    board.soil_sim = switch soil { "online" => 2, "simulated" => 1, _ => 0 };
    board.rain_sim = switch rain { "online" => 2, "simulated" => 1, _ => 0 };
    this.simulating = #{soil: board.soil_sim > 0, rain: board.rain_sim > 0};
    board
}

fn on_sky(value) {
    if value.id != "sky" { return; }
    if !value.ok {
        write(WIND, #{weather_failed: 1});
        return;
    }
    let now = value.body.current;
    this.sky_time = value.time_s;
    this.sky_speed = now.wind_speed_10m;
    this.sky_direction = if now.wind_direction_10m > 0 { now.wind_direction_10m } else { 360 };
    // Real values for the field, used where no sensor is plugged in. Moisture arrives in m3/m3.
    this.online = #{moist1: now.soil_moisture_0_to_1cm * 100.0, moist2: now.soil_moisture_3_to_9cm * 100.0,
        moist3: now.soil_moisture_9_to_27cm * 100.0, temp1: now.soil_temperature_0cm, temp2: now.soil_temperature_6cm,
        temp3: now.soil_temperature_18cm, lux: now.shortwave_radiation * 110.0, rain_mm: value.body.daily.precipitation_sum[0]};
    // "2026-12-13T09:45", local time; 0 degrees means unknown to the feed, so north is 360.
    let clock = now.time.sub_string(11, 5).split(":");
    // Serbian winter time, one hour ahead of UTC.
    let synced = ((value.time_s + 3600.0) % 86400.0).to_int() / 60;
    // Month and day of the answer in front of the time it arrived: 13 Dec 11:40 is 12131140.
    let stamp = parse_int(now.time.sub_string(5, 2)) * 1000000 + parse_int(now.time.sub_string(8, 2)) * 10000
        + synced / 60 * 100 + synced % 60;
    cmd("SaveTwinData", #{name: "weather-sync", json: #{stamp: stamp, direction: this.sky_direction}.to_json()});
    write(WIND, #{weather_stamp: stamp, weather_failed: 0, weather_synced_hhmm: synced / 60 * 100 + synced % 60,
        weather_hhmm: parse_int(clock[0]) * 100 + parse_int(clock[1])});
    write(BOARD, #{sky_valid: 1, sky_day: now.is_day, sky_wm2: now.shortwave_radiation,
        sky_cloud: now.cloud_cover, sky_wind: now.wind_speed_10m, sky_rain: now.precipitation});
}

// The dropdown that is open: 0 none, then the cards in reading order.
fn menu_code(card) { switch card { "wind" => 1, "moist" => 2, "temp" => 3, "light" => 4, "rain" => 5, "ec" => 6, _ => 0 } }

fn on_event(me, evt, ctx) {
    if evt.name == "twin.data" {
        let v = evt.value;
        if v.name == "weather-sync" && v.found == true && this.sky_time == 0.0 {
            write(WIND, #{weather_stamp: v.data.stamp});
            // The last direction the weather service gave, until it answers again.
            if "direction" in v.data { this.sky_direction = v.data.direction; }
        }
        return;
    }
    if evt.name == "runtime.ui.action" && evt.value.action == "soil_king.simulate" { this.simulate = !this.simulate; }
    if evt.name == "runtime.ui.action" && evt.value.action == "soil_king.wind_speed" { this.speed_on = !this.speed_on; }
    if evt.name == "runtime.ui.action" && evt.value.action == "soil_king.wind_direction" { this.direction_on = !this.direction_on; }
    if evt.name == "runtime.ui.action" {
        for card in ["wind", "moist", "temp", "light", "rain", "ec"] {
            if evt.value.action == "soil_king.menu_" + card { this.menu = if this.menu == card { "" } else { card }; }
        }
        for kind in ["wind", "soil", "rain"] {
            for choice in ["auto", "sensor", "online", "simulated"] {
                if evt.value.action == "soil_king.set_" + kind + "_" + choice {
                    this.source[kind] = choice;
                    this.menu = "";
                }
            }
        }
    }
    if evt.name == "modbus.snapshot" { this.on_snapshot(evt.value); }
    if evt.name == "fetch.json" { this.on_sky(evt.value); }
}
