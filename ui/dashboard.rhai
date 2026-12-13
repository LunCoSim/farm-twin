fn project(facts) {
    if facts.surface_id == "camera-status" {
        let items = [];
        for camera in facts.cameras {
            items.push(#{key: camera.name, label: camera.label, group: camera.group,
                        action: "camera.select.path." + camera.name});
        }
        if facts.director_available {
            items.push(#{key:"__director__",label:"Follow scene camera",action:"camera.resume.director",group:"Scene views"});
        }
        items.push(#{key:"__image_settings__",label:"Image controls",action:"camera.image.settings",group:"Image controls"});
        return #{visible:true, properties: #{active_label:facts.active_label, camera_items:items, dropdown_width:"360px", dropdown_max_height:"420px"}};
    }
    if facts.surface_id == "sensor-board" { return #{visible: true, properties: sensors(facts.inputs)}; }
    if facts.surface_id == "farm-log" { return #{visible: true, properties: log_view(facts.inputs)}; }
    if facts.surface_id == "farm-audit" { return #{visible: true, properties: audit_view(facts.inputs)}; }
    if facts.surface_id == "farm-setup" { return #{visible: true, properties: setup_view(facts.inputs)}; }
    if facts.surface_id == "farm-store" || facts.surface_id == "farm-overview" || facts.surface_id == "field-datasets" { return #{visible: true, properties: #{}}; }
    if facts.surface_id == "data-sources" { return #{visible: true, properties: data_status(facts.inputs)}; }
    if facts.surface_id == "drone-hud" { return #{visible: facts.control_owner == "local" && facts.inputs.battery_percent != (), properties: drone_hud(facts.inputs)}; }
    if facts.surface_id == "farm-info" { return #{visible: true, properties: #{}}; }
    if facts.surface_id == "tractor-hud" { return #{visible: facts.control_owner == "local" && facts.inputs.pedal != (), properties: tractor_hud(facts.inputs)}; }
    if facts.surface_id != "soil-king" { return #{visible:false, properties:#{}}; }
    #{visible: true, properties: dashboard(facts.inputs)}
}
fn rounded(x, precision) {
    let value = (x * precision).round() / precision;
    if value == value.floor() { return value.to_int().to_string(); }
    value.to_string()
}

fn two(n) { if n < 10 { "0" + n } else { "" + n } }
fn iso_day(value) {
    let stamp = value.to_int().to_string();
    if stamp.len() < 8 { return stamp; }
    stamp.sub_string(0,4) + "-" + stamp.sub_string(4,2) + "-" + stamp.sub_string(6,2)
}
fn compass(azimuth) {
    ["N","NE","E","SE","S","SW","W","NW"][((azimuth + 22.5) / 45.0).to_int() % 8]
}

fn selected(yes) { if yes { "#c9dfa3" } else { "#e9ebdf" } }
fn shown(yes) { if yes { "flex" } else { "none" } }

fn two_digits(value) {
    if value < 10 { "0" + value } else { value.to_string() }
}

fn leap(year) { year % 4 == 0 && (year % 100 != 0 || year % 400 == 0) }

fn sample_utc(stamp) {
    if stamp <= 0.0 || stamp >= 253402300800.0 { return "Sample time unavailable"; }
    let seconds = stamp.floor().to_int();
    let days = seconds / 86400;
    // Every 400 Gregorian years contain 146097 days.
    let year = 1970 + (days / 146097) * 400;
    days %= 146097;
    let year_length = if leap(year) { 366 } else { 365 };
    while days >= year_length {
        days -= year_length;
        year += 1;
        year_length = if leap(year) { 366 } else { 365 };
    }
    let february = if leap(year) { 29 } else { 28 };
    let month_lengths = [31, february, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
    let month = 1;
    for length in month_lengths {
        if days < length { break; }
        days -= length;
        month += 1;
    }
    let hour = seconds / 3600 % 24;
    let minute = seconds / 60 % 60;
    "Sample " + year + "-" + two_digits(month) + "-" + two_digits(days + 1)
        + "  " + two_digits(hour) + ":" + two_digits(minute) + " UTC"
}

fn dashboard(p) {
    if p.stage == () { return #{headline:"Loading field"}; }
    let code = p.decision.to_int();
    let plan = p.budget > 0.5;
    let movie = p.stage > 0.0;
    let layers = p.layers_open == 1.0;
    let source = switch p.source_kind.to_int() {
        1 => "SIMULATED REPLAY", 2 => "LIVE BENCH", 3 => "RECORDED", 4 => "FIELD", _ => "SIMULATED"
    };
    let label = if p.cenej > 0.5 { "Čenej" } else { "Field" };
    let place = if p.example_pin > 0.5 { "Map pin" } else { "Probe 1" };
    let d = #{
        farm_show: shown(!plan), steps_show: shown(!plan && movie), layers_show: shown(!plan && layers),
        layers_label: if layers { "Map options −" } else { "Map options +" }, layers_color: selected(layers),
        parcel: label + "  ·  " + rounded(p.area_ha,100.0) + " ha",
        source: source + "   /   PROBE 1",
        placement: place,
        headline: "Check irrigation", advice: "Start with Works, below.",
        tone: "#d7e9aa", result_color: "#1a3428", caption1: "WETNESS / 100", caption2: "CHANGE", caption3: "GOAL",
        index: "–", change: "–", target: "–", bar_width: "0%", sample: "No current sample",
        progress: "", control: "",
        grid_label: "Grid off",
        legend: "Farm layout © OpenStreetMap contributors", legend_color: "#789443",
        grid_color: selected(p.selected_grid >= 0.0), satellite_color: selected(p.overlay > 0.5),
        view_title: "Greenness",
        replay_show: shown(!plan && p.can_play > 0.5), mark_show: shown(!plan && p.can_mark > 0.5),
        live_show: shown(!plan && p.can_mark < 0.5 && p.can_play < 0.5), fuel_show: shown(plan),
        replay_label: "Checking the soil first", soil: "Soil map not available",
        date_label: "", sun_label: "", weather: "", texture: ""
    };
    let stamp = iso_day(p.image_day);
    d.when_show = shown(!plan && p.date_count != () && p.date_count > 0.0);
    if d.when_show == "flex" {
        d.date_label = "Image " + stamp + "   " + p.date_pos.to_int() + " / " + p.date_count.to_int();
        let minute = p.local_minute.to_int();
        let clock = two(minute / 60) + ":" + two(minute % 60);
        d.sun_label = if p.sun_elevation > 0.0 {
            clock + "   sun " + p.sun_elevation.round().to_int() + "° " + compass(p.sun_azimuth)
        } else { clock + "   sun is down" };
        d.weather = "Weather data unavailable";
        if p.rain_7d >= 0.0 {
            d.weather = "7 days: rain " + rounded(p.rain_7d,10.0) + " mm   /   evaporation " + rounded(p.et0_7d,1.0)
                + " mm   /   " + rounded(p.tmax,1.0) + " °C";
        }
        d.texture = if p.sand >= 0.0 && p.silt >= 0.0 {
            "Sand " + rounded(p.sand,10.0) + "%   /   silt " + rounded(p.silt,10.0) + "%"
        } else { "" };
    }
    let sample = if p.ndvi_pin < -1.0 { "no reading" } else { rounded(p.ndvi_pin,10000.0) };
    d.image = "Greenness " + stamp + "  ·  probe " + sample + "  /  field " + rounded(p.ndvi_field,10000.0);
    if p.clay_mean >= 0.0 {
        d.soil = "Clay about " + rounded(p.clay_mean,10.0) + "%";
        if p.clay_low >= 0.0 && p.clay_high >= 0.0 {
            d.soil += "  ·  could be " + rounded(p.clay_low,10.0) + "-" + rounded(p.clay_high,10.0) + "%";
        }
    }
    let storage = p.soil_storage_mm;
    d.soil_capacity = if storage != () && storage >= 0.0 {
        "Top 30 cm can hold " + rounded(storage,10.0) + " mm of water"
    } else { "Soil water not known" };
    let modeled = p.modeled_vwc_pct;
    d.water_show = shown(!plan && modeled != () && modeled >= 0.0);
    d.water_estimate = if d.water_show == "flex" {
        "Soil water " + iso_day(p.modeled_water_day) + ": " + rounded(modeled,10.0) + "%"
    } else { "" };
    d.drip_show = shown(!plan && movie);
    let missed = movie && p.drip_missed > 0.5;
    d.drip_note = if missed { "Blocked" } else { "Side view" };
    // The same half-ellipsoid as the drawing (scenarios/drip.rhai).
    let minutes = if p.drip_minutes == () { 0.0 } else { p.drip_minutes };
    let deficit = if storage != () && storage > 0.0 { storage / 600.0 } else { 0.05 };
    let radius = (max(0.0, minutes) * 2.0 / 60000.0 / (2.09439510239 * 1.2 * deficit)) ** (1.0 / 3.0);
    let wet = "" + min(43, (200.0 * radius).round().to_int()) + " cm wide, " + min(30, (120.0 * radius).round().to_int()) + " cm deep";
    d.drip_size = if missed { "Probe 1 stays dry: check its dripper" } else { "Both wet: " + wet };
    d.drip_soil = if storage != () && storage > 0.0 {
        "Soil half dry at the start"
    } else { "Soil a bit dry at the start" };
    d.chart_show = shown(!plan && p.chart_ready != () && p.chart_ready > 0.5);
    d.chart_marks = if d.chart_show == "flex" {
        let goal = p.level_start + p.rise_target;
        let note = if goal > 100.0 { " (off-scale)" } else { "" };
        "Start " + rounded(p.level_start,10.0) + "  ·  goal " + rounded(goal,10.0) + note
    } else { "" };
    if p.sensor_ready > 0.5 {
        d.index = rounded(p.wetness*100.0,10.0);
        d.bar_width = rounded(p.wetness*100.0,1.0) + "%";
        if p.sample_time_s != () { d.sample = sample_utc(p.sample_time_s); }
    }
    if code == 1 {
        d.headline = "Checking the soil first";
        d.advice = p.ready_samples.to_int().to_string() + " of 3 readings before watering";
        if p.ready_samples >= 3.0 {
            d.headline = "Probe ready";
            d.advice = if p.can_mark > 0.5 { "Mark the start when you water." } else { "Waiting for the watering event." };
        }
    }
    if code >= 2 && code <= 4 {
        d.target = "+" + rounded(p.rise_target,10.0);
        let sign = if p.delta_points >= 0.0 { "+" } else { "" };
        d.change = sign + rounded(p.delta_points,10.0);
        d.replay_label = "Checking response   /   " + rounded(p.remaining,10.0) + " s left";
        if code == 2 {
            d.headline = "Watching the probe";
            d.advice = "Started at   " + rounded(p.level_start,10.0);
            d.tone = "#98e8ef";
            d.result_color = "#17363b";
        }
        if code == 3 {
            d.headline = "Water reached the probe";
            d.advice = "Probe 1 responded as expected.";
        }
        if code == 4 {
            d.headline = "Inspect the drip line";
            d.advice = "Check the dripper next to Probe 1.";
            d.legend = "Orange marks the inspection area";
            d.legend_color = "#b85024";
            d.tone = "#ffb781";
            d.result_color = "#493023";
        }
    }
    if code == 5 {
        d.headline = "Not enough readings";
        d.advice = "Check the probe and try again.";
        d.tone = "#ffe09c";
        d.result_color = "#413728";
        d.replay_label = "Waiting for fresh readings";
    }
    if p.source_kind > 1.0 && p.can_mark < 0.5 && code != 2 { d.replay_label = "External probe connected"; }
    if movie {
        d.progress = "Watering   " + rounded(p.drip_minutes,100.0) + " / 15 min";
        d.control = if p.running > 0.5 { "Pause" } else if p.drip_minutes >= 15.0 { "Replay" } else { "Resume" };
        d.legend = if missed { "Orange: check here · Blue: watered" } else { "Light blue: water arriving · Blue: watered" };
        d.legend_color = "#167a8a";
    }
    if p.selected_grid >= 0.0 {
        let sizes = [p.size_a,p.size_b,p.size_c];
        d.grid_label = "Grid  " + rounded(sizes[p.selected_grid.to_int()],100.0) + " m";
    }
    if p.selected_grid < 0.0 { d.legend = "Grid hidden  ·  Choose a size in Layers"; d.legend_color = "#777d6f"; }
    if p.overlay > 0.5 {
        d.view_title = "Crops";
        d.legend = "Greenness  ·  Gold weaker, green stronger";
        d.legend_color = "#ad790f";
    }
    if layers && p.grid_limit != () && p.grid_limit != 0.0 {
        d.legend = if p.grid_limit < 0.0 { "Finer grid unavailable for this field" }
            else { "Widest grid for this field" };
        d.legend_color = "#c87527";
    }
    if plan {
        d.source = "PLANNING   /   DIESEL";
        d.headline = "One cultivation pass";
        d.advice = "5075E Cab   /   2.5 m cultivator";
        d.caption1 = "LOW  L";
        d.caption2 = "TYPICAL  L";
        d.caption3 = "HIGH  L";
        d.index = rounded(p.low_l,100.0);
        d.change = rounded(p.diesel,100.0);
        d.target = rounded(p.high_l,100.0);
        d.bar_width = "0%";
        d.progress = rounded(p.rate,100.0) + " L per hectare";
        d.control = "";
        d.legend = "Purple: where the tractor drives";
        d.tone = "#e1d3ff";
        d.result_color = "#3c3050";
    }
    for i in 1..6 {
        d["stage" + i] = if i == p.stage.to_int() { "#89ccd7" }
            else if i < p.stage.to_int() { "#cae4e6" } else { "#e9ebdf" };
    }
    // With nothing measured yet, show what is known about the field rather than dashes.
    if d.index == "–" && p.ndvi_field >= -1.0 && p.clay_mean >= 0.0 && p.rain_7d >= 0.0 {
        d.caption1 = "GREENNESS";
        d.index = rounded(p.ndvi_field, 100.0);
        d.caption2 = "CLAY";
        d.change = rounded(p.clay_mean, 1.0) + " %";
        d.caption3 = "RAIN, 7 DAYS";
        d.target = rounded(p.rain_7d, 10.0) + " mm";
    }
    // Map options swaps the watering pictures for the field's background facts.
    d.details_show = shown(!plan && layers);
    if d.details_show == "flex" { d.drip_show = "none"; d.chart_show = "none"; }
    d
}

// One decimal, as the sensors report it.
fn tenth(x) { let v = (x * 10.0).round() / 10.0; v.to_string() }

fn feed_state(valid, stamp) {
    if stamp <= 0.0 { #{text: "Not connected", color: "#9aa0ad"} }
    else if valid > 0.5 { #{text: "Live", color: "#1a9d5c"} }
    else { #{text: "No new readings", color: "#d9730d"} }
}

// A time of day given as hhmm, written HH:MM.
fn clock_text(hhmm) {
    if hhmm == () || hhmm < 0.0 { "" } else { two(hhmm.to_int() / 100) + ":" + two(hhmm.to_int() % 100) }
}

// When a sensor was last heard: "now" while it is live, else its Serbian winter time.
fn heard(valid, stamp) {
    if valid > 0.5 { return "now"; }
    let minutes = ((stamp + 3600.0) % 86400.0).to_int() / 60;
    "last " + two(minutes / 60) + ":" + two(minutes % 60)
}

// Where the shown wind comes from, when it was fetched, and whether it is still being fetched.
fn wind_status(valid, mode, synced, failed) {
    let at = clock_text(synced);
    let offline = failed != () && failed > 0.5;
    if valid > 0.5 && mode != () && mode.to_int() == 3 {
        return #{pill: if offline { "No internet" } else { "Open-Meteo" }, color: if offline { "#d9730d" } else { "#2f7fd8" },
            note: "Open-Meteo  ·  " + if offline { "no internet since " } else { "" } + at};
    }
    if valid > 0.5 && mode != () && mode.to_int() == 1 { return #{pill: "Simulated", color: "#c27c0e", note: "Simulation"}; }
    if valid > 0.5 { return #{pill: "Sensor", color: "#1a9d5c", note: "USB sensor  ·  now"}; }
    if at == "" {
        return if offline { #{pill: "No internet", color: "#d9730d", note: "Retrying..."} }
            else { #{pill: "Fetching", color: "#9aa0ad", note: "Open-Meteo  ·  fetching..."} };
    }
    #{pill: "Out of date", color: "#d9730d", note: "Open-Meteo  ·  last " + at}
}

// The source button names what answers now, and says "Auto" while the choice is left to Soil King.
fn chosen(choice, shown, failed) {
    let c = if choice == () { 0 } else { choice.to_int() };
    if c == 0 { return "Auto · " + shown; }
    if c == 1 && shown != "Sensor" && shown != "Live" { return "No sensor"; }
    if c == 2 && (shown == "Not connected" || shown == "Fetching") {
        return if failed != () && failed > 0.5 { "No internet" } else { "Waiting for weather" };
    }
    shown
}

fn wind_direction_note(hhmm) { if hhmm != () && hhmm >= 0.0 { "Open-Meteo" } else { "simulated" } }

fn sensors(p) {
    if p.wind_time_s == () { return #{}; }
    let wind = wind_status(p.wind_valid, p.wind_mode, p.wind_synced, p.wind_failed);
    let speed_on = p.wind_speed_on == () || p.wind_speed_on > 0.5;
    let direction_on = p.wind_direction_on == () || p.wind_direction_on > 0.5;
    if !speed_on { wind = #{pill: "Speed off", color: "#9aa0ad", note: "Speed is switched off"}; }
    if speed_on && p.wind_choice != () && p.wind_choice.to_int() == 1 && p.wind_valid < 0.5 {
        wind = #{pill: "No sensor", color: "#9aa0ad", note: "Plug in a wind sensor"};
    }
    let soil = feed_state(p.soil_valid, p.soil_time_s);
    let rain = feed_state(p.rain_valid, p.rain_time_s);
    let simulated = |flag| flag != () && flag > 0.5;
    let fetched = #{text: "Open-Meteo", color: "#2f7fd8"};
    let made = #{text: "Simulated", color: "#c27c0e"};
    let from_online = |flag| flag != () && flag > 1.5;
    if simulated.call(p.soil_sim) { soil = if from_online.call(p.soil_sim) { fetched } else { made }; }
    if simulated.call(p.rain_sim) { rain = if from_online.call(p.rain_sim) { fetched } else { made }; }
    if soil.text == "Live" { soil.text = "Sensor"; }
    if rain.text == "Live" { rain.text = "Sensor"; }
    let d = #{sim_label: if p.sim_on == () || p.sim_on > 0.5 { "Simulated sensors: ON" } else { "Simulated sensors: OFF" },
        wind_state: chosen(p.wind_choice, wind.pill, p.wind_failed), wind_dir_note: if direction_on { if p.wind_mode != () && p.wind_mode.to_int() == 1 { "simulated" } else { wind_direction_note(p.wind_hhmm) } } else { "switched off" },
        speed_label: if speed_on { "Speed ON" } else { "Speed OFF" }, direction_label: if direction_on { "Direction ON" } else { "Direction OFF" },
        needle_color: if direction_on { "#0f9d92" } else { "transparent" }, wind_color: wind.color, soil_state: chosen(p.soil_choice, soil.text, p.wind_failed), soil_color: soil.color,
        rain_state: chosen(p.rain_choice, rain.text, p.wind_failed), rain_color: rain.color, wind: "–", wind_note: wind.note, rain: "–", lux: "–",
        lux_note: "No reading", rain_note: "No reading", soil_source: "No sensor", ec_source: "No sensor", ec_state: "Not connected", ec_color: "#9aa0ad"};
    for i in 1..4 { d["m" + i] = "–"; d["t" + i] = "–"; d["e" + i] = "–"; }
    // Source dropdowns: which one is open, and the current choice of each sensor highlighted.
    let open = if p.menu == () { 0 } else { p.menu.to_int() };
    let cards = ["wind", "moist", "temp", "light", "rain", "ec"];
    for i in 0..cards.len() { d["menu_" + cards[i]] = if open == i + 1 { "flex" } else { "none" }; }
    let chosen_codes = #{wind: p.wind_choice, soil: p.soil_choice, rain: p.rain_choice};
    for kind in ["wind", "soil", "rain"] {
        let code = if chosen_codes[kind] == () { 0 } else { chosen_codes[kind].to_int() };
        for n in 0..4 { d["sel_" + kind + "_" + n] = if n == code { "#dcebfd" } else { "#ffffff" }; }
    }
    for id in ["wind", "moist", "temp", "light", "rain", "ec"] {
        d[id + "_lo"] = if p[id + "_lo"] == () { "–" } else { p[id + "_lo"].to_int().to_string() };
        d[id + "_hi"] = if p[id + "_hi"] == () { "–" } else { p[id + "_hi"].to_int().to_string() };
    }
    // The arrow of the compass points where the wind blows to.
    d.wind_turn = (((p.wind_from + 180.0).round().to_int()) % 360).to_string() + "deg";
    d.wind_from = if direction_on { "from " + compass(p.wind_from) + " " + p.wind_from.round().to_int() + "°" } else { "–" };
    // A stale value is withheld; the status pill says why.
    if p.wind_valid > 0.5 {
        d.wind = tenth(p.wind_speed);
        d.wind_note = wind.note + "  ·  " + tenth(p.wind_speed * 3.6) + " km/h";
    }
    if p.soil_valid > 0.5 {
        for i in 1..4 {
            d["m" + i] = tenth(p["moist" + i]);
            d["t" + i] = tenth(p["temp" + i]);
            d["e" + i] = if p["ec" + i] < 0.0 { "–" } else { p["ec" + i].to_int().to_string() };
        }
    }
    if p.rain_valid > 0.5 {
        d.rain = tenth(p.rain_mm);
        d.lux = p.lux.to_int().to_string();
    }
    // Every card names where its numbers come from and when.
    let at = clock_text(p.wind_synced);
    let origin = |flag, stamp, valid| if flag != () && flag > 1.5 { "Open-Meteo  ·  " + clock_text(p.wind_synced) }
        else if flag != () && flag > 0.5 { "Simulation" }
        else if stamp > 0.0 { "USB sensor  ·  " + heard(valid, stamp) }
        else { "No sensor" };
    d.soil_source = origin.call(p.soil_sim, p.soil_time_s, p.soil_valid);
    d.lux_note = origin.call(p.rain_sim, p.rain_time_s, p.rain_valid);
    d.rain_note = d.lux_note;
    if from_online.call(p.rain_sim) { d.rain_note = "Open-Meteo, today  ·  " + at; }
    // Internet was chosen and nothing has arrived: say what is being waited for.
    if p.rain_choice != () && p.rain_choice.to_int() == 2 && p.rain_time_s <= 0.0 {
        let why = if p.wind_failed != () && p.wind_failed > 0.5 { "retrying..." } else { "fetching..." };
        d.lux_note = "Open-Meteo  ·  " + why;
        d.rain_note = d.lux_note;
    }
    // Conductivity has no online source.
    d.ec_source = if p.soil_valid > 0.5 && p.ec1 >= 0.0 && from_online.call(p.soil_sim) { "Simulation" }
        else if from_online.call(p.soil_sim) { "No sensor" } else { d.soil_source };
    d.ec_state = chosen(p.soil_choice, if d.ec_source == "Simulation" { "Simulated" } else if d.ec_source == "No sensor" { "Not connected" } else { soil.text }, p.wind_failed);
    d.ec_color = if d.ec_source == "Simulation" { "#c27c0e" } else if d.ec_source == "No sensor" { "#9aa0ad" } else { soil.color };
    d
}

// The field drone's display: battery, motors, flight data and the wind it is flying in.
fn drone_hud(p) {
    if p.battery_percent == () { return #{}; }
    let modes = ["On the ground", "Hovering", "Flying", "Climbing", "Descending", "Low battery: landing"];
    let low = p.low_battery > 0.5;
    let wind = "–";
    let status = wind_status(p.wind_valid, p.wind_mode, p.wind_synced, p.wind_failed);
    let source = status.note + ": not applied";
    let speed_on = p.wind_speed_on == () || p.wind_speed_on > 0.5;
    let direction_on = p.wind_direction_on == () || p.wind_direction_on > 0.5;
    if !speed_on {
        wind = if direction_on { "from " + compass(p.wind_from_deg) } else { "off" };
        source = "Wind speed off: not applied";
    } else if p.wind_valid > 0.5 {
        wind = tenth(p.wind_speed) + " m/s" + if direction_on { " " + compass(p.wind_from_deg) } else { "" };
        source = status.note + if direction_on { "" } else { ": no direction, not applied" };
    }
    let push = sqrt(p.drag_x * p.drag_x + p.drag_z * p.drag_z);
    #{push: tenth(push) + " N", hold: if p.holding > 0.5 { "Position hold: ON  ·  resists wind" } else { "Position hold: OFF  ·  drifts with wind" },
      hold_bg: if p.holding > 0.5 { "#1f7a4a" } else { "#fbe6c2" },
      extra: "+" + p.drag_power_w.round().to_int().to_string() + " W",
      mode: modes[p.mode.to_int()], battery: p.battery_percent.round().to_int().to_string(),
      bar_width: p.battery_percent.round().to_int().to_string() + "%", tone: if low { "#d9730d" } else { "#1a9d5c" },
      warn: if low { "Battery low: land soon" } else { "Battery OK" },
      volts: tenth(p.volts), amps: tenth(p.amps), power: p.power_w.round().to_int().to_string(),
      remaining: p.remaining_min.to_int().to_string() + " min",
      rpm_fl: p.rpm_fl.round().to_int().to_string(), rpm_fr: p.rpm_fr.round().to_int().to_string(),
      rpm_rl: p.rpm_rl.round().to_int().to_string(), rpm_rr: p.rpm_rr.round().to_int().to_string(),
      altitude: tenth(if p.altitude > 0.31 { p.altitude - 0.31 } else { 0.0 }) + " m", speed: tenth(p.ground_speed) + " m/s",
      air: tenth(p.air_speed) + " m/s", heading: (p.heading_deg.round().to_int() % 360).to_string() + "° " + compass(p.heading_deg),
      home: tenth(sqrt((p.position_x - 3.0) * (p.position_x - 3.0) + (p.position_z + 42.0) * (p.position_z + 42.0))) + " m", wind: wind, wind_source: source}
}

fn tractor_hud(p) {
    if p.pedal == () { return #{}; }
    let speed = sqrt(p.velocity_x * p.velocity_x + p.velocity_z * p.velocity_z) * 3.6;
    // Heading from the yaw part of the orientation; -Z is north and the nose points along -Z.
    let heading = (360.0 - 2.0 * atan(p.quat_y, p.quat_w) * 180.0 / PI());
    heading = (heading.round().to_int() % 360 + 360) % 360;
    let dx = p.position_x + 22.0;
    let dz = p.position_z + 45.0;
    let share = (abs(p.pedal) * 100.0).round().to_int();
    let turn = (abs(p.wheel) * 100.0).round().to_int();
    #{speed: tenth(speed), gear: if p.pedal > 0.02 { "Forward" } else if p.pedal < -0.02 { "Reverse" } else { "Idle" },
      throttle: share.to_string() + " %", bar: share.to_string() + "%",
      steer: if turn < 2 { "Straight" } else { turn.to_string() + " % " + if p.wheel > 0.0 { "right" } else { "left" } },
      heading: heading.to_string() + "° " + compass(heading.to_float()), yard: tenth(sqrt(dx * dx + dz * dz)) + " m"}
}

// What each row of the data screen can honestly claim right now.
// mmddhhmm as "13 Dec 11:40".
fn stamp_text(stamp) {
    if stamp == () || stamp < 1000000.0 { return "–"; }
    let s = stamp.to_int();
    let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
    ((s / 10000) % 100).to_string() + " " + months[s / 1000000 - 1] + " " + clock_text(s % 10000)
}

fn data_status(p) {
    let sensor = |valid, seen| if valid == () || seen == () || seen <= 0.0 { ["Not connected", "#717684"] }
        else if valid > 0.5 { ["Live", "#1a9d5c"] } else { ["Stopped responding", "#d9730d"] };
    let sky = if p.sky_valid != () && p.sky_valid > 0.5 { ["Online", "#1a9d5c"] } else { ["Fetching", "#d9730d"] };
    let stored = ["Saved copy", "#2f7fd8"];
    let simulated = ["Simulated", "#c27c0e"];
    let soil = sensor.call(p.soil_valid, p.soil_time_s);
    let wind = sensor.call(p.wind_valid, p.wind_time_s);
    let rain = sensor.call(p.rain_valid, p.rain_time_s);
    if p.soil_sim != () && p.soil_sim > 0.5 { soil = if p.soil_sim > 1.5 { ["Open-Meteo", "#2f7fd8"] } else { simulated }; }
    if p.rain_sim != () && p.rain_sim > 0.5 { rain = if p.rain_sim > 1.5 { ["Open-Meteo", "#2f7fd8"] } else { simulated }; }
    if p.wind_mode != () && p.wind_mode.to_int() == 1 { wind = simulated; }
    if p.wind_mode != () && p.wind_mode.to_int() == 3 { wind = ["Open-Meteo", "#2f7fd8"]; }
    if p.wind_speed_on != () && p.wind_speed_on < 0.5 { wind = ["Speed off", "#9aa0ad"]; }
    // Until the weather service answers, the sensors it stands in for are still on their way.
    if sky[0] == "Fetching" {
        if soil[0] == "Not connected" { soil = sky; }
        if wind[0] == "Not connected" { wind = sky; }
        if rain[0] == "Not connected" { rain = sky; }
    }
    let rows = [soil, wind, rain, sky, stored, stored, stored, sky, simulated,
        ["Not surveyed", "#717684"], stored];
    let out = #{};
    for i in 0..rows.len() { out["s" + i] = rows[i][0]; out["c" + i] = rows[i][1]; }
    // Date and time of the last sync: one Open-Meteo answer serves every live row.
    let online = stamp_text(p.wind_stamp);
    let got = |state| if state == "Open-Meteo" || state == "Fetching" { online }
        else if state == "Live" || state == "Simulated" { "Now" } else { "–" };
    out.u0 = got.call(soil[0]);
    out.u1 = got.call(wind[0]);
    out.u2 = got.call(rain[0]);
    out.u3 = online;
    out
}

fn flex_if(shown) { if shown { "flex" } else { "none" } }

fn setup_view(p) {
    let open = if p.adding == () { 0 } else { p.adding.to_int() };
    let names = ["plot", "crop", "person", "machine", "adviser"];
    let out = #{};
    for i in 0..names.len() { out["f_" + names[i]] = flex_if(open == i + 1); }
    out
}

fn log_view(p) {
    let n = if p.count == () { 0 } else { p.count.to_int() };
    let kind = if p.kind == () { 1 } else { p.kind.to_int() };
    let spraying = kind == 1;
    let product = kind == 1 || kind == 2;
    let out = #{empty: flex_if(n == 0), full: flex_if(n > 0),
        examples: flex_if(p.examples != () && p.examples > 0.5), undo: flex_if(p.deleted != () && p.deleted > 0.5),
        msg: if p.warn != () && p.warn > 0.5 { "#c27c0e" } else { "#1a9d5c" },
        b_plot: flex_if(kind != 5), b_product: flex_if(product), b_lot: flex_if(kind == 0),
        b_person: flex_if(product || kind == 4), b_machine: flex_if(spraying), b_sky: flex_if(spraying),
        b_note: flex_if(kind != 0)};
    for i in 0..6 { out["bg" + i] = if i == kind { "#ffffff" } else { "#eef0f3" }; out["fg" + i] = if i == kind { "#d9432f" } else { "#525766" }; }
    out
}

fn audit_view(p) {
    let done = [p.e0, p.e1, p.e2, p.e3, p.e4];
    let out = #{};
    for i in 0..5 {
        let on = done[i] != () && done[i] > 0.5;
        out["badge" + i] = if on { "#1a9d5c" } else { "#d98c1f" };
        out["done" + i] = flex_if(on);
        out["todo" + i] = flex_if(!on);
    }
    let share = if p.share == () { 0.0 } else { p.share };
    out.bar = `${(share * 100.0).to_int()}%`;
    out
}
