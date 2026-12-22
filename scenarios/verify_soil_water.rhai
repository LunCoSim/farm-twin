// Verification `SoilKing::WaterIsConserved`: the daily balance and the drip section against
// reference values, and a water budget that closes over 90 days. The same budget check must
// reject a balance that loses its drainage.
import "soil_water" as soil;
import "drip" as drip;

const TEST_KIND = "headless";
// Storage limits of the bundled profile, checked in scripts/test_soil_water.py.
const FIELD_CAPACITY = 93.25;
const WILTING_POINT = 62.05;
const DEPTH_MM = 300.0;
const START_VWC = 0.27;

fn simulation_dependencies(me, ctx) {
    #{modelica_entities: [], entity_reads: [], entity_writes: [], query_reads: [], required_inputs: []}
}

fn near(a, b, tolerance) { a - b < tolerance && b - a < tolerance }

fn day(date, rain, runoff, irrigation, demand) {
    #{date: date, rain_mm: rain, runoff_mm: runoff, net_irrigation_mm: irrigation,
      crop_et_mm: demand, capillary_rise_mm: 0.0}
}

// Largest daily gap between water in, water out and the change in storage, in mm.
fn budget_error(days, result) {
    let storage = START_VWC * DEPTH_MM;
    let worst = 0.0;
    for i in 0..days.len() {
        let given = days[i];
        let got = result[i];
        let incoming = given.rain_mm - given.runoff_mm + given.net_irrigation_mm + given.capillary_rise_mm;
        let gap = storage + incoming - got[1] - got[4] - got[6];
        worst = max(worst, max(gap, -gap));
        storage = got[1];
    }
    worst
}

fn litres(shape, deficit) { 2.09439510239 * shape[0] * shape[0] * shape[1] * deficit * 1000.0 }

fn wet_rows(outlet, missed) {
    let rows = 0;
    for item in drip::section(15.0, 31.2, missed) {
        if item.key.starts_with("soil" + outlet + "_") { rows += 1; }
    }
    rows
}

fn on_start(me, ctx) { this.done = false; }

fn on_tick(me, ctx) {
    if this.done { return; }
    this.done = true;
    let checks = [];

    let days = [day("2026-08-10", 20.0, 1.0, 5.0, 2.0), day("2026-08-11", 0.0, 0.0, 0.0, 50.0)];
    let two = soil::daily_balance(FIELD_CAPACITY, WILTING_POINT, DEPTH_MM, START_VWC, days);
    checks.push(t_true(near(two[0][6], 9.75, 1e-6), "day 1 drains 9.75 mm: " + two[0][6]));
    checks.push(t_true(near(two[1][5], 18.8, 1e-6), "day 2 leaves 18.80 mm unmet: " + two[1][5]));
    checks.push(t_true(near(two[1][3], 0.0, 1e-6), "day 2 ends at the wilting point: " + two[1][3]));

    // Rain on every seventh day and irrigation on every fifth reach both storage limits.
    let season = [];
    for i in 0..90 {
        season.push(day("day " + i, if i % 7 == 0 { 28.0 } else { 0.0 }, if i % 14 == 0 { 3.0 } else { 0.0 },
            if i % 5 == 0 { 6.0 } else { 0.0 }, if i < 45 { 2.5 } else { 7.5 }));
    }
    let result = soil::daily_balance(FIELD_CAPACITY, WILTING_POINT, DEPTH_MM, START_VWC, season);
    let drained = 0.0;
    let unmet = 0.0;
    for row in result { drained += row[6]; unmet += row[5]; }
    checks.push(t_true(drained > 1.0 && unmet > 1.0,
        "the season reaches both limits: drained " + drained + ", unmet " + unmet));
    let error = budget_error(season, result);
    checks.push(t_true(error < 1e-6, "90 days conserve water: largest gap " + error + " mm"));

    // Negative fixture: the same season with the drainage lost.
    let leaking = [];
    for row in result { let copy = row; copy[6] = 0.0; leaking.push(copy); }
    let leak = budget_error(season, leaking);
    checks.push(t_true(leak > 1.0, "a balance that loses drainage is rejected: gap " + leak + " mm"));

    let full = drip::bulb(15.0, 2.0, 31.2);
    checks.push(t_true(near(litres(full, 0.052), 0.5, 1e-6), "a working dripper gives 0.50 L in 15 minutes"));
    checks.push(t_true(near(full[0], 0.1564, 1e-4) && near(full[1], 0.1877, 1e-4),
        "wetted radius 15.64 cm, depth 18.77 cm: " + full));
    checks.push(t_true(near(litres(drip::bulb(3.0, 2.0, 31.2), 0.052), 0.1, 1e-6), "0.10 L after 3 minutes"));
    checks.push(t_true(near(litres(drip::bulb(15.0, 2.0, 62.4), 0.104), 0.5, 1e-6),
        "the volume holds in soil that stores twice as much"));
    checks.push(t_true(near(litres(drip::bulb(15.0, 2.0, -1.0), 0.05), 0.5, 1e-6),
        "missing soil data uses the 0.05 fallback"));
    checks.push(t_true(drip::bulb(0.0, 2.0, 31.2)[0] == 0.0 && drip::bulb(15.0, 0.0, 31.2)[0] == 0.0,
        "no water before the start or from a blocked dripper"));
    // The blocked dripper is the one next to Probe 1 (outlet 0).
    checks.push(t_true(wet_rows(0, false) > 0 && wet_rows(1, false) > 0, "both drippers wet the soil"));
    checks.push(t_true(wet_rows(0, true) == 0 && wet_rows(1, true) > 0, "only the blocked dripper stays dry"));
    report_verdict(checks, "SOIL WATER", "SOIL_KING_SOIL_WATER");
}
