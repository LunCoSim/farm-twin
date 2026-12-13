// Project the samples used by the inspection onto the dashboard. Values are index points.
// The plot in ui/farm.css: 345 by 83 px.
const LEFT = 33.0;
const WIDTH = 305.0;
const TOP = 5.0;
const HEIGHT = 71.0;
const READINGS = "#145b45";
const BASELINE = "#738b80";
const GOAL = "#aa5427";
const WATERING = "#526985";
const TOO_WET = "#2f7fd8";
// An example limit on the 0-1 wetness index, not measured for this soil.
const TOO_WET_INDEX = 0.8;

fn px(value) { ((value * 10.0).round() / 10.0).to_string() + "px" }

fn item(key, x, y, width, height, angle, color) {
    #{key:key, l:px(x), t:px(y), w:px(width), h:px(height), r:angle.to_string() + "deg", c:color}
}

fn y(index) { TOP + HEIGHT * (1.0 - min(1.0, max(0.0, index))) }

fn x(seconds, first, window) { LEFT + WIDTH * (seconds - first) / (window - first) }

fn line(key, ax, ay, bx, by, width, color) {
    let dx = bx - ax;
    let dy = by - ay;
    let span = (dx * dx + dy * dy).sqrt();
    let angle = if dx == 0.0 { 90.0 } else { (dy / dx).atan().to_degrees() };
    item(key, (ax + bx - span) / 2.0, (ay + by - width) / 2.0, span, width, angle, color)
}

fn append_sample(chart, clock, wetness) {
    let last = chart.points[chart.points.len()-1];
    // Limit plot density on fast external feeds. The verdict still uses every accepted sample.
    if last[1] == () || last[0] < chart.mark || clock - last[0] >= 0.095 {
        chart.points.push([clock, wetness]);
    }
    chart
}

fn rows(chart, window) {
    if chart == () { return []; }
    let first = min(-2.0, chart.points[0][0] - chart.mark);
    let water_x = x(0.0, first, window);
    let baseline_y = y(chart.baseline);
    let goal_y = y(chart.goal);
    let items = [
        line("baseline", LEFT, baseline_y, LEFT + WIDTH, baseline_y, 1.0, BASELINE),
        line("watering", water_x, TOP, water_x, TOP + HEIGHT, 2.0, WATERING)
    ];
    if chart.goal <= 1.0 {
        for dash in 0..19 {
            let from = LEFT + 16.0 * dash.to_float();
            items.push(line("goal" + dash, from, goal_y, from + 8.0, goal_y, 2.0, GOAL));
        }
    }
    for dash in 0..19 {
        let from = LEFT + 16.0 * dash.to_float();
        items.push(line("wet" + dash, from, y(TOO_WET_INDEX), from + 8.0, y(TOO_WET_INDEX), 2.0, TOO_WET));
    }
    let previous = ();
    let i = 0;
    for point in chart.points {
        if point[1] == () { previous = (); continue; }
        let ax = x(min(window, point[0] - chart.mark), first, window);
        let ay = y(point[1]);
        if previous != () {
            items.push(line("trace" + i, previous[0], previous[1], ax, ay, 2.5, READINGS));
        }
        items.push(item("sample" + i, ax - 3.0, ay - 3.0, 6.0, 6.0, 0.0, READINGS));
        previous = [ax, ay];
        i += 1;
    }
    items
}
