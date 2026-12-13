// The Field data page: every prepared satellite date with its greenness and weather.
import "date_catalog" as catalog;

fn simulation_dependencies(me, ctx) {
    let panel = find_path("/World/DatasetsPanel");
    let panels = if panel > 0 { [panel] } else { [] };
    #{modelica_entities: panels, entity_reads: [], entity_writes: panels, query_reads: [], required_inputs: []}
}

fn on_start(me, ctx) { this.published = false; this.clock = 1.0; }

// The NDVI colour ramp of the maps.
fn ramp(v) {
    if v < 0.2 { "#d49f4c" } else if v < 0.4 { "#c4b24f" } else if v < 0.65 { "#7da455" }
    else if v < 0.85 { "#3c7a49" } else { "#194e3b" }
}

fn month(n) { ["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"][n - 1] }

// Bar height as a share of the tallest value in its row.
fn share(value, top) { "" + (value * 92.0 / top + 1.0).to_int() + "%" }

fn columns() {
    let dates = catalog::dates();
    let hot = 0.0; let dry = 0.0; let wet = 0.0;
    for d in dates {
        if d.tmax_c > hot { hot = d.tmax_c; }
        if d.et0_7d_mm > dry { dry = d.et0_7d_mm; }
        if d.rain_7d_mm > wet { wet = d.rain_7d_mm; }
    }
    let out = [];
    for d in dates {
        let md = d.day % 10000;
        out.push(#{key: "" + d.day, date: "" + (md % 100) + " " + month(md / 100),
            ndvi: "" + ((d.ndvi_field * 100.0).round() / 100.0), color: ramp(d.ndvi_field), green: share(d.ndvi_field, 1.0),
            temp: "" + d.tmax_c.round().to_int() + " °C", hot: share(d.tmax_c, hot),
            et0: "" + d.et0_7d_mm.round().to_int() + " mm", dry: share(d.et0_7d_mm, dry),
            rain: "" + d.rain_7d_mm + " mm", wet: share(d.rain_7d_mm, wet)});
    }
    out
}

fn on_tick(me, ctx) {
    this.clock += dt();
    if this.published || this.clock < 1.0 { return; }
    this.clock = 0.0;
    let done = cmd("SetRuntimeUiDataSource", #{namespace: "field-datasets", source: "dates", items: this.columns()});
    this.published = done.ok == true;
}
