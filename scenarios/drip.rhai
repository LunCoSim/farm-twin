// Representative row section. All distances are metres, time is simulated minutes.
// Half-ellipsoid, V_water = (2 pi / 3) r^2 depth delta_theta.
fn bulb(minutes, litres_per_hour, storage_mm) {
    let deficit = if storage_mm != () && storage_mm > 0.0 { storage_mm / 600.0 } else { 0.05 };
    let volume = max(0.0, minutes) * max(0.0, litres_per_hour) / 60000.0;
    let aspect = 1.2;
    let radius = (volume / (2.09439510239 * aspect * deficit)) ** (1.0 / 3.0);
    [radius, radius * aspect]
}

fn strip(key, x, y, w, h, c) {
    // The panel draws this section at 1.15 times these units (ui/farm.css).
    let px = |v| (v * 1.15).round().to_string()+"px";
    #{key:key, l:px.call(x), t:px.call(y), w:px.call(w), h:px.call(h), r:"0deg", c:c}
}

// The soil cut open at both probes, 345 px wide: at each one the dripper, the wet soil under it
// (3 units per centimetre down to 30 cm) and the probe beside it. A blocked dripper is the one
// next to probe 1.
fn section(minutes, storage, missed) {
    let items = [strip("pipe", 6.0, 3.0, 288.0, 3.0, "#354e46")];
    for i in 0..2 {
        let x = 66.0 + i.to_float() * 150.0;
        let dry = missed && i == 0;
        items.push(strip("out"+i, x-7.0, 0.0, 14.0, 11.0, if dry { "#ef702a" } else { "#00bcd4" }));
        let shape = bulb(minutes, if dry { 0.0 } else { 2.0 }, storage);
        for j in 0..15 {
            let z = j.to_float() * 0.02;
            if z >= shape[1] { break; }
            let ratio = z / shape[1];
            let w = min(64.0, 300.0 * shape[0] * (1.0 - ratio*ratio).sqrt());
            let color = if ratio > 0.76 { "#29c7dc" } else if ratio > 0.4 { "#168bbd" } else { "#235691" };
            items.push(strip("soil"+i+"_"+j, x-w, 11.0+6.0*j.to_float(), 2.0*w, 7.0, color));
        }
        items.push(strip("rod"+i, x+24.0, 2.0, 5.0, 62.0, "#3b3f46"));
        items.push(strip("head"+i, x+19.0, 0.0, 15.0, 9.0, "#1f2329"));
    }
    items
}
