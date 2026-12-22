// The farm's own records: blocks, crops, warehouse, people, machines, the work log and the
// evidence an audit asks for. Kept in .lunco/data/farm-log.json on this computer; nothing is
// uploaded. A caller may name another document with the `document` parameter (the tests do). The advisor gets a file only when the farmer saves one.
// Record fields follow GLOBALG.A.P. IFA v6 Smart, fruit and vegetables (Sep 2022).

fn kinds() { ["Harvest", "Spray", "Fertilise", "Water", "Work", "Cost"] }

fn documents() {
    [["soil", "Soil analysis"], ["water", "Water analysis"], ["residue", "Product residue analysis"],
    ["mrl", "Residue limits of the destination market"], ["training", "Worker training records"]]
}

fn storage_items() {
    [["locked", "Locked, only trained people get in"],
    ["away", "Away from living areas, packing and harvest"],
    ["vent", "Ventilated"],
    ["light", "Light enough to read every label"],
    ["measure", "Measuring cups and scales are there"],
    ["original", "Products in their original containers"],
    ["liquids", "Liquids never above powders or granules"],
    ["shelves", "Shelves do not soak up spills"],
    ["bund", "Spill tray holds 110% of the largest container"],
    ["spill", "Spill kit: sand, brush, dustpan, bags"],
    ["accident", "Accident procedure and phone numbers posted"],
    ["firstaid", "Eyewash, clean water and first aid kit"],
    ["apart", "Fertiliser kept apart from pesticides"],
    ["empties", "Empty containers rinsed 3 times and locked away"]]
}

fn choices(slot) {
    switch slot {
        "sky" => ["Sunny", "Cloudy", "Overcast", "After rain"],
        "ptype" => ["Pesticide", "Fertiliser"],
        "pform" => ["Liquid (L)", "Powder (kg)", "Granules (kg)"],
        "mtype" => ["Sprayer", "Backpack sprayer", "Spreader", "Tractor", "Irrigation pump", "Other"],
        _ => [],
    }
}

fn simulation_dependencies(me, ctx) {
    let feeds = [find_path("/World/WindFeed"), find_path("/World/SensorFeed")];
    let panels = [find_path("/World/LogPanel"), find_path("/World/AuditPanel"), find_path("/World/SetupPanel")];
    // The log also runs without its screens; an unknown id would reject the whole script.
    feeds = feeds.filter(|id| id > 0);
    panels = panels.filter(|id| id > 0);
    #{modelica_entities: panels, entity_reads: feeds, entity_writes: panels,
      query_reads: [], required_inputs: []}
}

fn blank() {
    #{next: 1, adviser: "", crops: [], plots: [], products: [], receipts: [], people: [],
      machines: [], entries: [], evidence: #{}, storage: #{}}
}

fn on_start(me, ctx) {
    this.document = if ctx.document == () { "farm-log" } else { ctx.document };
    this.db = this.blank();
    for name in ["Maize", "Wheat", "Soybean", "Sunflower"] {
        this.db.crops.push(#{id: this.new_id(), name: name, variety: "", example: false});
    }
    this.sel = #{};
    this.adding = "";   // the Farm setup form that is open
    this.loaded = false;
    this.kind = 1;
    this.now = 0.0;
    this.trash = ();
    this.message = "";
    this.warn = false;
    this.published = false;
    this.shown_at = 0.0;
    this.warm = 0;
    this.clock = 0.0;
    subscribe("runtime.ui.action");
    subscribe("twin.data");
    subscribe("modbus.snapshot");
    let clear = #{date: "", amount: "", note: ""};
    for name in this.text_fields() { clear[name] = ""; }
    this.render(clear);
    cmd("LoadTwinData", #{name: this.document});
}

// Inputs outside the daily log form.
fn text_fields() {
    ["pl_name", "pl_area", "pl_where", "cr_name", "cr_variety", "pe_name", "adviser", "ma_name",
     "ma_checked", "pr_name", "pr_ingredient", "pr_phi", "rc_qty", "rc_date", "rc_invoice",
     "rc_supplier", "rc_expiry", "proof_soil", "proof_water", "proof_residue", "proof_mrl",
     "proof_training"]
}

fn new_id() {
    let id = "i" + this.db.next;
    this.db.next += 1;
    id
}

// ---------------------------------------------------------------- dates
fn date_of(unix_s) {
    let z = (unix_s.to_int() + 3600) / 86400 + 719468;
    let era = z / 146097;
    let doe = z - era * 146097;
    let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = doy - (153 * mp + 2) / 5 + 1;
    let m = if mp < 10 { mp + 3 } else { mp - 9 };
    let y = yoe + era * 400 + if m <= 2 { 1 } else { 0 };
    let mm = if m < 10 { "0" + m } else { "" + m };
    let dd = if d < 10 { "0" + d } else { "" + d };
    "" + y + "-" + mm + "-" + dd
}

// Day number of a YYYY-MM-DD text, or () when it is not a date.
fn day_no(s) {
    if type_of(s) != "string" || s.len() != 10 { return (); }
    let y = 0; let m = 0; let d = 0;
    try {
        y = parse_int(s.sub_string(0, 4));
        m = parse_int(s.sub_string(5, 2));
        d = parse_int(s.sub_string(8, 2));
    } catch { return (); }
    if m < 1 || m > 12 || d < 1 || d > 31 { return (); }
    if m <= 2 { y -= 1; }
    let era = y / 400;
    let yoe = y - era * 400;
    let mp = (m + 9) % 12;
    let doy = (153 * mp + 2) / 5 + d - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    era * 146097 + doe - 719468
}

fn date_plus(s, days) { this.date_of((this.day_no(s) + days) * 86400) }

fn today() { if this.now > 0.0 { this.date_of(this.now) } else { "" } }

// ---------------------------------------------------------------- lookups
fn find_by(list, id) {
    for item in list { if item.id == id { return item; } }
    ()
}

fn index_of(list, id) {
    for i in 0..list.len() { if list[i].id == id { return i; } }
    -1
}

fn crop_label(id) {
    let c = this.find_by(this.db.crops, id);
    if c == () { return ""; }
    if c.variety == "" { c.name } else { c.name + " " + c.variety }
}

fn received(id) {
    let sum = 0.0;
    for r in this.db.receipts { if r.product == id { sum += r.qty; } }
    sum
}

fn used(id) {
    let sum = 0.0;
    for e in this.db.entries { if e.product_id == id { sum += e.amount; } }
    sum
}

fn stock(id) { round((this.received(id) - this.used(id)) * 100.0) / 100.0 }

fn unit_of(entry) {
    if entry.unit != () && entry.unit != "" { return entry.unit; }
    switch entry.kind { "Harvest" => "kg", "Spray" => "L", "Water" => "mm", "Work" => "h", "Cost" => "RSD", _ => "" }
}

// Earliest date a block may be harvested on the given day, or "" when nothing holds it back.
fn blocked_until(plot_id, date) {
    let day = this.day_no(date);
    if day == () { return ""; }
    let free_on = "";
    for e in this.db.entries {
        if e.kind != "Spray" || e.plot_id != plot_id || e.phi == () { continue; }
        let sprayed = this.day_no(e.date);
        if sprayed == () || day < sprayed || day >= sprayed + e.phi { continue; }
        let free = this.date_plus(e.date, e.phi);
        if free > free_on { free_on = free; }
    }
    free_on
}

// ---------------------------------------------------------------- events
fn on_event(me, evt, ctx) {
    let v = evt.value;
    if type_of(v) != "map" { return; }
    if v.action != () { this.act(v.action, v.parameters); return; }
    if v.name == this.document && v.found != () {
        if v.found && v.data.entries != () { this.adopt(v.data); }
        this.loaded = true;
        this.render(#{});
        return;
    }
    if this.now == 0.0 && v.time_s != () && v.time_s > 0 {
        this.now = v.time_s;
        this.shown_at = v.time_s;
        this.warm = 0;
        // Light workbench menu to match the screens, for this session only.
        cmd("SetTheme", #{mode: "light", persist: false});
        this.render(#{date: this.today(), rc_date: this.today()});
    } else if !this.published {
        this.render(#{});
    } else if this.loaded && this.warm < 6 && v.time_s != () && v.time_s > this.shown_at + 1.0 {
        // The screens' models start after the script; repeat while they come up.
        this.shown_at = v.time_s;
        this.warm += 1;
        this.render(#{});
    }
}

// Take a saved file, filling in what older versions did not store.
fn adopt(data) {
    let db = this.blank();
    for key in db.keys() { if key in data { db[key] = data[key]; } }
    if !("crops" in data) { db.crops = this.db.crops; db.next = this.db.next; }
    for i in 0..db.entries.len() {
        let e = db.entries[i];
        for key in ["plot", "plot_id", "crop", "product", "product_id", "ingredient", "lot", "person",
                    "machine", "weather", "detail", "unit"] {
            if !(key in e) { e[key] = ""; }
        }
        if !("phi" in e) { e.phi = (); }
        if !("id" in e) { e.id = "i" + db.next; db.next += 1; }
        db.entries[i] = e;
    }
    this.db = db;
}

fn act(action, params) {
    if !action.starts_with("farm.") || !this.loaded { return; }
    let p = if params == () { #{} } else { params };
    let fields = if p.fields == () { #{} } else { p.fields };
    let clear = #{};
    this.message = "";
    this.warn = false;

    if action == "farm.pick" {
        if p.key == "__new" {
            // "+ Add ..." opens the screen where that list is kept.
            let back = #{};
            back[p.slot] = if this.sel[p.slot] == () { "" } else { this.sel[p.slot] };
            cmd("SetRuntimeUiFormValues", #{form_id: "farm", values: back});
            if p.slot != "product" { this.adding = p.slot; this.render(#{}); }
            cmd("ActivatePerspective", #{id: if p.slot == "product" { "twin/store" } else { "twin/setup" }});
            return;
        }
        this.sel[p.slot] = p.key;
        this.render(clear);
        return;
    }
    if action == "farm.kind" {
        this.kind = parse_int(p.kind);
        this.render(#{amount: "", note: ""});
        return;
    }
    if action == "farm.day" {
        if this.now > 0.0 { clear.date = this.date_of(this.now - 86400.0 * parse_int(p.ago)); }
        this.render(clear);
        return;
    }
    if action == "farm.show" {
        // Only one form is open at a time; Cancel sends "close".
        this.adding = if p.what == "close" || this.adding == p.what { "" } else { p.what };
        this.render(#{pl_name: "", pl_area: "", pl_where: "", cr_name: "", cr_variety: "", pe_name: "",
            adviser: this.db.adviser, ma_name: "", ma_checked: ""});
        return;
    }
    if action == "farm.open" {
        cmd("ActivatePerspective", #{id: p.place});
        return;
    }
    if action == "farm.export" {
        this.export_copy(p.costs == "yes");
        return;
    }

    if action == "farm.add" { clear = this.add_entry(fields); }
    else if action == "farm.delete" { this.delete_entry(p.item); }
    else if action == "farm.undo" {
        if this.trash != () { this.place(this.trash); this.trash = (); this.message = "The entry is back."; }
    }
    else if action == "farm.example" { this.load_example(); }
    else if action == "farm.unexample" { this.remove_example(); }
    else if action == "farm.plot_add" { clear = this.add_plot(fields); }
    else if action == "farm.crop_add" { clear = this.add_crop(fields); }
    else if action == "farm.person_add" { clear = this.add_person(fields); }
    else if action == "farm.adviser" {
        this.db.adviser = this.text(fields, "adviser");
        this.message = "Saved who decides on treatments.";
    }
    else if action == "farm.machine_add" { clear = this.add_machine(fields); }
    else if action == "farm.machine_checked" {
        let i = this.index_of(this.db.machines, p.item);
        if i >= 0 && this.today() != "" { this.db.machines[i].checked = this.today(); this.message = "Marked as checked today."; }
    }
    else if action == "farm.remove" { this.remove_item(p.list, p.item); }
    else if action == "farm.product_add" { clear = this.add_product(fields); }
    else if action == "farm.receive" { clear = this.add_receipt(fields); }
    else if action == "farm.store_toggle" {
        this.db.storage[p.item] = !(this.db.storage[p.item] == true);
    }
    else if action == "farm.proof" {
        let key = "proof_" + p.item;
        let found = this.text(fields, key);
        if found == "" { this.fail("Type the report number or file name in that line first."); }
        else { this.db.evidence[p.item] = found; clear[key] = ""; this.message = "Saved."; }
    }
    else if action == "farm.unproof" {
        clear["proof_" + p.item] = this.db.evidence[p.item];
        this.db.evidence.remove(p.item);
    }
    else { return; }
    // A form that saved closes itself; one with a mistake stays open.
    if !this.warn && action in ["farm.plot_add", "farm.crop_add", "farm.person_add", "farm.adviser", "farm.machine_add"] {
        this.adding = "";
    }
    this.save();
    this.render(clear);
}

fn save() {
    let done = cmd("SaveTwinData", #{name: this.document, json: this.db.to_json()});
    if done.ok != true { this.fail("NOT SAVED: " + done.error); }
}

fn fail(text) { this.message = text; this.warn = true; }

fn text(fields, name) {
    let s = if fields[name] == () { "" } else { fields[name] };
    s.trim();
    s
}

fn number(fields, name) {
    let s = this.text(fields, name);
    s.replace(",", ".");
    let x = -1.0;
    try { x = parse_float(s); } catch { x = -1.0; }
    x
}

// ---------------------------------------------------------------- the work log
// Entries are kept in date order, so the newest is always listed first.
fn place(entry) {
    let at = this.db.entries.len();
    while at > 0 && this.db.entries[at - 1].date > entry.date { at -= 1; }
    this.db.entries.insert(at, entry);
}

fn entry(date, kind) {
    #{id: this.new_id(), date: date, kind: kind, amount: 0.0, unit: "", plot: "", plot_id: "",
      crop: "", product: "", product_id: "", ingredient: "", phi: (), lot: "", person: "",
      machine: "", weather: "", detail: "", example: false}
}

fn add_entry(fields) {
    let kind = this.kinds()[this.kind];
    let date = this.text(fields, "date");
    if this.day_no(date) == () { this.fail("Give the date as year-month-day, or press Today."); return #{}; }
    let e = this.entry(date, kind);
    e.detail = this.text(fields, "note");

    let plot = this.find_by(this.db.plots, this.sel.plot);
    if kind != "Cost" {
        if plot == () { this.fail("Choose the block."); return #{}; }
        e.plot = plot.name;
        e.plot_id = plot.id;
        e.crop = this.crop_label(plot.crop);
    }
    if kind == "Spray" || kind == "Fertilise" {
        let product = this.find_by(this.db.products, this.sel.product);
        let wanted = if kind == "Spray" { "Pesticide" } else { "Fertiliser" };
        if product == () || product.sort != wanted { this.fail("Choose the product from the warehouse."); return #{}; }
        e.product = product.name;
        e.product_id = product.id;
        e.ingredient = product.ingredient;
        e.unit = product.unit;
        if kind == "Spray" { e.phi = product.phi; }
    }
    if kind == "Spray" || kind == "Fertilise" || kind == "Work" {
        let person = this.find_by(this.db.people, this.sel.person);
        if person == () { this.fail("Choose who did it."); return #{}; }
        e.person = person.name;
    }
    if kind == "Spray" {
        let machine = this.find_by(this.db.machines, this.sel.machine);
        if machine == () { this.fail("Choose the sprayer or tool used."); return #{}; }
        e.machine = machine.name;
        if this.sel.sky == () { this.fail("Choose what the sky was like."); return #{}; }
        e.weather = this.sel.sky;
        // The Twin adds the wind it measured, only while the sensor is really answering.
        let feed = find_path("/World/WindFeed");
        if get(feed, "valid") > 0.5 {
            e.weather += ", wind " + (round(get(feed, "wind_speed") * 10.0) / 10.0) + " m/s";
        }
        if e.detail == "" { this.fail("Say against what: the pest, disease or weed."); return #{}; }
    }
    if (kind == "Work" || kind == "Cost") && e.detail == "" { this.fail("Say what it was."); return #{}; }

    e.amount = this.number(fields, "amount");
    if e.amount <= 0.0 { this.fail("Give the amount as a number above zero."); return #{}; }

    if kind == "Harvest" {
        let lot = this.sel.lot;
        if lot == () || lot == "new" {
            let base = "" + e.plot + "-" + date.sub_string(5, 2) + date.sub_string(8, 2);
            lot = base;
        }
        e.lot = lot;
    }

    this.place(e);
    this.message = "Saved: " + kind + ", " + e.amount + " " + this.unit_of(e) + ".";
    if kind == "Spray" && e.phi != () && e.phi > 0 {
        this.message = "Saved. Do not harvest " + e.plot + " before " + this.date_plus(date, e.phi) + ".";
    }
    if e.product_id != "" && this.stock(e.product_id) < 0.0 {
        this.fail("Saved, but the warehouse now shows less than none. Record the delivery.");
    }
    if kind == "Harvest" {
        let free_on = this.blocked_until(e.plot_id, date);
        if free_on != "" { this.fail("Saved, but this is inside the preharvest interval (until " + free_on + "). Tell your advisor."); }
        else { this.message = "Saved: " + e.amount + " kg, lot " + e.lot + "."; }
    }
    #{amount: "", note: ""}
}

fn delete_entry(id) {
    let i = this.index_of(this.db.entries, id);
    if i < 0 { return; }
    this.trash = this.db.entries.remove(i);
    this.message = "Deleted " + this.trash.kind + " of " + this.trash.date + ".";
}

// ---------------------------------------------------------------- farm setup
fn add_plot(fields) {
    let name = this.text(fields, "pl_name");
    let area = this.number(fields, "pl_area");
    if name == "" { this.fail("Give the block a name."); return #{}; }
    if area <= 0.0 { this.fail("Give the block's area in hectares."); return #{}; }
    if this.find_by(this.db.crops, this.sel.crop) == () { this.fail("Choose the crop growing on it."); return #{}; }
    for x in this.db.plots { if x.name == name { this.fail("There is already a block with that name."); return #{}; } }
    this.db.plots.push(#{id: this.new_id(), name: name, area: area, crop: this.sel.crop,
        spot: this.text(fields, "pl_where"), example: false});
    this.message = "Block " + name + " added.";
    #{pl_name: "", pl_area: "", pl_where: ""}
}

fn add_crop(fields) {
    let name = this.text(fields, "cr_name");
    if name == "" { this.fail("Give the crop a name."); return #{}; }
    this.db.crops.push(#{id: this.new_id(), name: name, variety: this.text(fields, "cr_variety"), example: false});
    this.message = "Crop added.";
    #{cr_name: "", cr_variety: ""}
}

fn add_person(fields) {
    let name = this.text(fields, "pe_name");
    if name == "" { this.fail("Give the person's full name."); return #{}; }
    this.db.people.push(#{id: this.new_id(), name: name, example: false});
    this.message = "Person added.";
    #{pe_name: ""}
}

fn add_machine(fields) {
    let name = this.text(fields, "ma_name");
    let checked = this.text(fields, "ma_checked");
    if name == "" { this.fail("Give the machine a name."); return #{}; }
    if this.sel.mtype == () { this.fail("Choose what kind of machine it is."); return #{}; }
    if checked != "" && this.day_no(checked) == () { this.fail("Give the check date as year-month-day, or leave it empty."); return #{}; }
    this.db.machines.push(#{id: this.new_id(), name: name, sort: this.sel.mtype, checked: checked, example: false});
    this.message = "Machine added.";
    #{ma_name: "", ma_checked: ""}
}

fn remove_item(list, id) {
    let items = this.db[list];
    let i = this.index_of(items, id);
    if i < 0 { return; }
    if list == "crops" {
        for x in this.db.plots { if x.crop == id { this.fail("A block still grows this crop."); return; } }
    }
    if list == "products" && this.used(id) > 0.0 { this.fail("This product is in your records, so it stays."); return; }
    items.remove(i);
    this.db[list] = items;
    if list == "products" {
        let kept = [];
        for r in this.db.receipts { if r.product != id { kept.push(r); } }
        this.db.receipts = kept;
    }
    this.message = "Removed.";
}

// ---------------------------------------------------------------- warehouse
fn add_product(fields) {
    let name = this.text(fields, "pr_name");
    let ingredient = this.text(fields, "pr_ingredient");
    if name == "" { this.fail("Give the product's trade name."); return #{}; }
    if this.sel.ptype == () { this.fail("Choose pesticide or fertiliser."); return #{}; }
    if this.sel.pform == () { this.fail("Choose liquid, powder or granules."); return #{}; }
    let phi = ();
    if this.sel.ptype == "Pesticide" {
        if ingredient == "" { this.fail("Give the active ingredient from the label."); return #{}; }
        let days = this.number(fields, "pr_phi");
        if days < 0.0 { this.fail("Give the preharvest interval from the label, in days."); return #{}; }
        phi = days.to_int();
    }
    let unit = if this.sel.pform.starts_with("Liquid") { "L" } else { "kg" };
    let form = this.sel.pform;
    this.db.products.push(#{id: this.new_id(), name: name, sort: this.sel.ptype, form: form,
        ingredient: ingredient, phi: phi, unit: unit, example: false});
    this.sel.stockproduct = this.db.products[this.db.products.len() - 1].id;
    this.message = "Product added. Now record what you received.";
    #{pr_name: "", pr_ingredient: "", pr_phi: ""}
}

fn add_receipt(fields) {
    let product = this.find_by(this.db.products, this.sel.stockproduct);
    if product == () { this.fail("Choose the product received."); return #{}; }
    let qty = this.number(fields, "rc_qty");
    if qty <= 0.0 { this.fail("Give the quantity as a number above zero."); return #{}; }
    let date = this.text(fields, "rc_date");
    if this.day_no(date) == () { this.fail("Give the delivery date as year-month-day."); return #{}; }
    let expiry = this.text(fields, "rc_expiry");
    if expiry != "" && this.day_no(expiry) == () { this.fail("Give the expiry date as year-month-day, or leave it empty."); return #{}; }
    this.db.receipts.push(#{id: this.new_id(), product: product.id, qty: qty, date: date,
        invoice: this.text(fields, "rc_invoice"), supplier: this.text(fields, "rc_supplier"),
        expiry: expiry, example: false});
    this.message = "Received " + qty + " " + product.unit + " of " + product.name + ".";
    #{rc_qty: "", rc_invoice: "", rc_supplier: "", rc_expiry: ""}
}

// ---------------------------------------------------------------- example farm
fn example_entry(date, kind, plot, amount, detail) {
    let e = this.entry(date, kind);
    e.amount = amount;
    e.detail = detail;
    e.example = true;
    if plot != () {
        e.plot = plot.name;
        e.plot_id = plot.id;
        e.crop = this.crop_label(plot.crop);
    }
    e
}

// A filled-in winter wheat season, matching what the satellite saw on the field: green
// in April and May, cut by late June, bare soil in August.
fn example_product(name, sort, form, ingredient, phi) {
    let unit = if form.starts_with("Liquid") { "L" } else { "kg" };
    let product = #{id: this.new_id(), name: name, sort: sort, form: form, ingredient: ingredient,
        phi: phi, unit: unit, example: true};
    this.db.products.push(product);
    product
}

fn example_job(date, kind, plot, amount, detail, who, machine) {
    let e = this.example_entry(date, kind, plot, amount, detail);
    e.person = who;
    e.machine = machine;
    this.place(e);
}

fn example_use(date, kind, plot, product, amount, detail, who, machine, weather) {
    let e = this.example_entry(date, kind, plot, amount, detail);
    e.product = product.name; e.product_id = product.id; e.unit = product.unit;
    if kind == "Spray" { e.ingredient = product.ingredient; e.phi = product.phi; }
    e.person = who; e.machine = machine; e.weather = weather;
    this.place(e);
}

fn load_example() {
    if this.db.entries.len() > 0 || this.db.plots.len() > 0 { this.fail("This needs an empty log."); return; }
    let wheat = this.db.crops[1].id;
    let a = #{id: this.new_id(), name: "Block A", area: 1.96, crop: wheat, spot: "north side", example: true};
    let b = #{id: this.new_id(), name: "Block B", area: 1.96, crop: wheat, spot: "south side", example: true};
    this.db.plots = [a, b];
    let petar = "Petar Jovanović";
    let milan = "Milan Kovač";
    for name in [petar, milan, "Jelena Ilić"] {
        this.db.people.push(#{id: this.new_id(), name: name, example: true});
    }
    this.db.adviser = "Ana";
    let sprayer = "Field sprayer 600 L";
    let tractor = "John Deere 5075E Cab";   // the tractor of the fuel plan, equipment/README.md
    let spreader = "Fertiliser spreader";
    let pump = "Drip pump";
    for m in [[sprayer, "Sprayer", "2026-03-15"], [tractor, "Tractor", "2026-02-20"],
              [spreader, "Spreader", "2026-03-10"], [pump, "Irrigation pump", "2026-04-02"],
              ["Field cultivator 2.5 m", "Other", ""], ["Field drone", "Other", ""]] {
        this.db.machines.push(#{id: this.new_id(), name: m[0], sort: m[1], checked: m[2], example: true});
    }

    let npk = this.example_product("NPK 15-15-15", "Fertiliser", "Granules (kg)", "N P K", ());
    let urea = this.example_product("Urea 46 %", "Fertiliser", "Granules (kg)", "N", ());
    let herbicide = this.example_product("Tribenuron 75 WG", "Pesticide", "Powder (kg)", "tribenuron-methyl", 60);
    let fungicide = this.example_product("Tebuconazole 250 EW", "Pesticide", "Liquid (L)", "tebuconazole", 35);
    let insecticide = this.example_product("Lambda 50 CS", "Pesticide", "Liquid (L)", "lambda-cyhalothrin", 28);
    for r in [[npk, 1200.0, "2025-10-06", "R-2025-311", ""], [urea, 800.0, "2026-02-18", "R-2026-041", ""],
              [herbicide, 0.5, "2026-03-20", "R-2026-077", "2028-03-01"],
              [fungicide, 10.0, "2026-04-15", "R-2026-102", "2028-04-01"],
              [insecticide, 2.0, "2026-05-08", "R-2026-133", "2027-05-01"]] {
        this.db.receipts.push(#{id: this.new_id(), product: r[0].id, qty: r[1], date: r[2],
            invoice: r[3], supplier: "Farm supply co-op", expiry: r[4], example: true});
    }

    for plot in [a, b] {
        this.example_use("2025-10-14", "Fertilise", plot, npk, 500.0, "Before sowing", petar, spreader, "Sunny");
    }
    this.example_job("2025-10-16", "Work", a, 3.5, "Seedbed preparation", milan, tractor);
    this.example_job("2025-10-18", "Work", a, 4.0, "Sowing winter wheat", milan, tractor);
    this.example_job("2025-10-19", "Work", b, 4.0, "Sowing winter wheat", milan, tractor);
    for plot in [a, b] {
        this.example_use("2026-03-05", "Fertilise", plot, urea, 200.0, "Spring top dressing", petar, spreader, "Cloudy");
        this.example_use("2026-04-07", "Spray", plot, herbicide, 0.04, "broadleaf weeds", petar, sprayer, "Cloudy, wind 1.5 m/s");
        this.example_use("2026-04-28", "Spray", plot, fungicide, 2.0, "leaf rust", petar, sprayer, "Sunny, wind 1.2 m/s");
    }
    this.example_use("2026-05-19", "Spray", b, insecticide, 0.3, "cereal leaf beetle", petar, sprayer, "Overcast, wind 0.8 m/s");
    for day in ["2026-05-07", "2026-05-23", "2026-06-04"] {
        this.example_job(day, "Water", a, 18.0, "Drip line", milan, pump);
        this.example_job(day, "Water", b, 18.0, "Drip line", milan, pump);
    }
    for h in [["2026-07-01", a, 12900.0, "A-0701"], ["2026-07-02", b, 12400.0, "B-0702"]] {
        let e = this.example_entry(h[0], "Harvest", h[1], h[2], "");
        e.lot = h[3]; e.person = milan;
        this.place(e);
    }
    this.example_job("2026-07-10", "Work", a, 2.5, "Straw baling", milan, tractor);
    this.example_job("2026-08-04", "Work", a, 3.0, "Stubble disking", petar, tractor);
    this.example_job("2026-08-05", "Work", b, 3.0, "Stubble disking", petar, tractor);
    this.example_job("2026-10-21", "Work", a, 5.0, "Autumn ploughing", petar, tractor);
    this.example_job("2026-10-22", "Work", b, 5.0, "Autumn ploughing", petar, tractor);
    for c in [["2025-10-10", 38500.0, "Seed, 900 kg"], ["2025-10-14", 62000.0, "NPK fertiliser"],
              ["2026-02-18", 48000.0, "Urea"], ["2026-04-15", 21500.0, "Crop protection"],
              ["2026-07-02", 31000.0, "Combine harvester service"], ["2026-07-06", 12500.0, "Grain transport"],
              ["2026-09-12", 4200.0, "Soil analysis"]] {
        this.place(this.example_entry(c[0], "Cost", (), c[1], c[2]));
    }

    this.db.evidence.soil = "EX-SOIL-2026-114";
    this.db.evidence.water = "EX-WATER-2026-052";
    this.db.evidence.training = "EX-TRAINING-2026-03";
    for item in this.storage_items() {
        if item[0] != "accident" && item[0] != "empties" { this.db.storage[item[0]] = true; }
    }
    this.message = "Farm filled in.";
}

fn without_examples(items) {
    let kept = [];
    for x in items { if x.example != true { kept.push(x); } }
    kept
}

fn remove_example() {
    let had_example = false;
    for plot in this.db.plots { if plot.example { had_example = true; } }
    for key in ["entries", "plots", "products", "receipts", "people", "machines"] {
        this.db[key] = this.without_examples(this.db[key]);
    }
    // The example names an adviser only in a log that started empty.
    if had_example && this.db.adviser == "Ana" { this.db.adviser = ""; }
    if had_example {
        this.db.storage = #{};
        for key in this.db.evidence.keys() {
            if this.db.evidence[key].starts_with("EX-") { this.db.evidence.remove(key); }
        }
    }
    this.sel = #{};
    this.message = "Starter records cleared.";
}

// ---------------------------------------------------------------- audit
fn of_kind(kind) {
    let out = [];
    for e in this.db.entries { if e.kind == kind { out.push(e); } }
    out
}

fn check(list, id, title, ok, note, screen) {
    let button = if screen == "twin/log" { "Open farm log" } else if screen == "twin/store" { "Open warehouse" } else { "Open farm setup" };
    list.push(#{key: id, title: title, note: note, badge: if ok { "Done" } else { "To do" },
        pill: if ok { "#1a9d5c" } else { "#d98c1f" }, place: screen, button: button});
    list
}

fn checks() {
    let list = [];

    let plots = this.db.plots;
    let complete = plots.len() > 0;
    for x in plots { if x.area <= 0.0 || this.crop_label(x.crop) == "" { complete = false; } }
    list = this.check(list, "plots", "Blocks with crop and area", complete, "" + plots.len() + " blocks", "twin/setup");

    let sprays = this.of_kind("Spray");
    let gaps = 0;
    for e in sprays {
        if e.crop == "" || e.ingredient == "" || e.phi == () || e.person == "" || e.machine == "" || e.weather == "" { gaps += 1; }
    }
    let note = "" + sprays.len() + " sprays, " + gaps + " with missing fields";
    if this.db.adviser == "" { note = "Name who decides on treatments in Farm setup"; }
    list = this.check(list, "sprays", "Spray records complete", sprays.len() > 0 && gaps == 0 && this.db.adviser != "", note, "twin/log");

    let harvests = this.of_kind("Harvest");
    let early = 0;
    let untraced = 0;
    for e in harvests {
        if this.blocked_until(e.plot_id, e.date) != "" { early += 1; }
        if e.lot == "" { untraced += 1; }
    }
    list = this.check(list, "phi", "Preharvest intervals respected", harvests.len() > 0 && early == 0,
        "" + harvests.len() + " harvests, " + early + " picked too early", "twin/log");
    list = this.check(list, "lots", "Harvest lots traceable", harvests.len() > 0 && untraced == 0,
        "" + untraced + " harvests without a lot", "twin/log");

    let ferts = this.of_kind("Fertilise").len();
    list = this.check(list, "ferts", "Fertiliser records", ferts > 0, "" + ferts + " recorded", "twin/log");
    let waters = this.of_kind("Water").len();
    list = this.check(list, "water_use", "Irrigation water records", waters > 0, "" + waters + " recorded", "twin/log");

    let products = this.db.products;
    let short = 0;
    for x in products { if this.stock(x.id) < 0.0 { short += 1; } }
    let unbilled = 0;
    for r in this.db.receipts { if r.invoice == "" { unbilled += 1; } }
    list = this.check(list, "stock", "Stock list with invoices", products.len() > 0 && short == 0 && unbilled == 0,
        "" + products.len() + " products, " + unbilled + " deliveries without invoice, " + short + " below zero", "twin/store");

    let ticked = 0;
    for item in this.storage_items() { if this.db.storage[item[0]] == true { ticked += 1; } }
    let total = this.storage_items().len();
    list = this.check(list, "storage", "Pesticide storage checklist", ticked == total, "" + ticked + " of " + total + " points confirmed", "twin/store");

    let sprayers = 0;
    let stale = 0;
    let now = this.day_no(this.today());
    for m in this.db.machines {
        if m.sort != "Sprayer" && m.sort != "Backpack sprayer" { continue; }
        sprayers += 1;
        let day = this.day_no(m.checked);
        if day == () || now == () || now - day > 365 { stale += 1; }
    }
    list = this.check(list, "calibration", "Sprayers calibrated in the last 12 months", sprayers > 0 && stale == 0,
        "" + sprayers + " sprayers, " + stale + " overdue", "twin/setup");
    list
}

// ---------------------------------------------------------------- what the screens show
fn options(labels, keys) {
    let items = [];
    for i in 0..keys.len() {
        if items.len() >= 120 { break; }
        items.push(#{key: keys[i], label: labels[i]});
    }
    items
}

fn publish(namespace, source, items) {
    let done = cmd("SetRuntimeUiDataSource", #{namespace: namespace, source: source, items: items});
    if done.ok != true { this.published = false; }
}

fn simple_options(slot) {
    this.options(this.choices(slot), this.choices(slot))
}

fn list_options(list, add_label) {
    let keys = [];
    let labels = [];
    for x in list { keys.push(x.id); labels.push(x.name); }
    if add_label != "" { keys.push("__new"); labels.push(add_label); }
    this.options(labels, keys)
}

fn entry_rows() {
    let rows = [];
    let n = this.db.entries.len();
    for i in 0..n {
        if rows.len() >= 120 { break; }
        let e = this.db.entries[n - 1 - i];
        let what = [];
        for part in [e.plot, e.product, e.detail] { if part != "" { what.push(part); } }
        if e.lot != "" { what.push("lot " + e.lot); }
        let title = "";
        for part in what { title = if title == "" { part } else { title + " · " + part }; }
        let more = [];
        for part in [e.crop, e.person, e.machine, e.weather] { if part != "" { more.push(part); } }
        let sub = "";
        for part in more { sub = if sub == "" { part } else { sub + " · " + part }; }
        rows.push(#{key: e.id, date: e.date, kind: e.kind, title: title, sub: sub,
            amount: "" + e.amount + " " + this.unit_of(e)});
    }
    rows
}

fn stock_rows() {
    let rows = [];
    for x in this.db.products {
        let have = this.stock(x.id);
        let expiry = "";
        let invoice = 0;
        for r in this.db.receipts {
            if r.product != x.id { continue; }
            if r.expiry != "" && (expiry == "" || r.expiry < expiry) { expiry = r.expiry; }
        }
        let sub = x.sort + " · " + x.form;
        if x.ingredient != "" { sub += " · " + x.ingredient; }
        let info = if x.sort != "Pesticide" { "" } else { "wait " + x.phi + " days before harvest" };
        let alert = "";
        let color = if have < this.received(x.id) * 0.2 || have <= 0.0 { AMBER } else { GREEN };
        if expiry != "" {
            alert = "expires " + expiry;
            if this.today() != "" && expiry < this.today() { alert = "EXPIRED " + expiry; color = "#c93c3c"; }
        }
        if have < 0.0 { alert = "record the delivery"; color = "#c93c3c"; }
        rows.push(#{key: x.id, name: x.name, sub: sub, info: info, alert: alert, color: color,
            stock: "" + have + " " + x.unit, fill: this.percent(have, this.received(x.id))});
    }
    rows
}

fn render(extra) {
    this.published = true;
    let kind = this.kinds()[this.kind];

    // dropdown contents
    this.publish("farm-log", "dd_plot", this.list_options(this.db.plots, "+ Add a block in Farm setup"));
    let wanted = if kind == "Fertilise" { "Fertiliser" } else { "Pesticide" };
    let keys = [];
    let labels = [];
    for x in this.db.products {
        if x.sort != wanted { continue; }
        keys.push(x.id);
        labels.push(x.name + "  (" + this.stock(x.id) + " " + x.unit + " in stock)");
    }
    keys.push("__new");
    labels.push("+ Add a product in the Warehouse");
    this.publish("farm-log", "dd_product", this.options(labels, keys));
    let lots = ["new"];
    let lot_labels = ["New lot (named for you)"];
    for e in this.db.entries {
        if e.kind == "Harvest" && e.lot != "" && e.plot_id == this.sel.plot && !(e.lot in lots) {
            lots.push(e.lot);
            lot_labels.push(e.lot);
        }
    }
    this.publish("farm-log", "dd_lot", this.options(lot_labels, lots));
    this.publish("farm-log", "dd_person", this.list_options(this.db.people, "+ Add a person in Farm setup"));
    this.publish("farm-log", "dd_machine", this.list_options(this.db.machines, "+ Add a machine in Farm setup"));
    this.publish("farm-log", "dd_sky", this.simple_options("sky"));
    let crop_keys = [];
    let crop_labels = [];
    for c in this.db.crops { crop_keys.push(c.id); crop_labels.push(this.crop_label(c.id)); }
    this.publish("farm-setup", "dd_crop", this.options(crop_labels, crop_keys));
    this.publish("farm-setup", "dd_mtype", this.simple_options("mtype"));
    this.publish("farm-store", "dd_stockproduct", this.list_options(this.db.products, ""));
    this.publish("farm-store", "dd_ptype", this.simple_options("ptype"));
    this.publish("farm-store", "dd_pform", this.simple_options("pform"));

    // lists
    this.publish("farm-log", "entries", this.entry_rows());
    let plots = [];
    for x in this.db.plots {
        let sub = "" + x.area + " ha · " + this.crop_label(x.crop);
        if x.spot != "" { sub += " · " + x.spot; }
        let free_on = this.blocked_until(x.id, this.today());
        if free_on != "" { sub += " · do not harvest before " + free_on; }
        plots.push(#{key: x.id, name: x.name, sub: sub, list: "plots"});
    }
    this.publish("farm-setup", "plots", plots);
    let crops = [];
    for c in this.db.crops {
        let used = 0;
        for x in this.db.plots { if x.crop == c.id { used += 1; } }
        let sub = if used == 0 { "not planted" } else if used == 1 { "on 1 block" } else { "on " + used + " blocks" };
        if c.variety != "" { sub = c.variety + " · " + sub; }
        crops.push(#{key: c.id, name: c.name, sub: sub, list: "crops"});
    }
    this.publish("farm-setup", "crops", crops);
    let people = [];
    for x in this.db.people { people.push(#{key: x.id, name: x.name, sub: "", list: "people"}); }
    this.publish("farm-setup", "people", people);
    let machines = [];
    for x in this.db.machines {
        let sub = x.sort + " · " + (if x.checked == "" { "never checked" } else { "checked " + x.checked });
        machines.push(#{key: x.id, name: x.name, sub: sub, list: "machines", check: "flex"});
    }
    this.publish("farm-setup", "machines", machines);
    this.publish("farm-store", "stock", this.stock_rows());
    let store = [];
    for item in this.storage_items() {
        let ok = this.db.storage[item[0]] == true;
        store.push(#{key: item[0], title: item[1], mark: if ok { "Yes" } else { "No" },
            pill: if ok { "#1a9d5c" } else { "#d98c1f" }});
    }
    this.publish("farm-store", "storage", store);
    let checks = this.checks();
    this.publish("farm-audit", "checks", checks);
    this.publish_overview();

    // texts
    let values = extra;
    // The selects show whichever row matches the field.
    for slot in ["plot", "product", "lot", "person", "machine", "sky", "crop", "mtype", "stockproduct", "ptype", "pform"] {
        values[slot] = if this.sel[slot] == () { "" } else { this.sel[slot] };
    }
    cmd("SetRuntimeUiFormValues", #{form_id: "farm", values: values});

    let questions = ["Note", "Against what?", "Note", "How?", "What work?", "What for?"];
    let amounts = ["Kilograms", "Amount used", "Amount used", "Millimetres", "Hours", "Cost in RSD"];
    let product = this.find_by(this.db.products, this.sel.product);
    let unit = if product != () && (kind == "Spray" || kind == "Fertilise") { product.unit } else {
        ["kg", "", "", "mm", "h", "RSD"][this.kind] };
    let hint = "";
    let free_on = this.blocked_until(this.sel.plot, this.today());
    if kind == "Harvest" && free_on != "" { hint = "Do not harvest this block before " + free_on + "."; }
    let total_kg = 0.0;
    let spent = 0.0;
    let hours = 0.0;
    let sprays = 0;
    for e in this.db.entries {
        if e.kind == "Harvest" { total_kg += e.amount; }
        if e.kind == "Cost" { spent += e.amount; }
        if e.kind == "Work" { hours += e.amount; }
        if e.kind == "Spray" { sprays += 1; }
    }
    let ready = 0;
    for c in checks { if c.badge == "Done" { ready += 1; } }
    let flags = [];
    let docs = this.documents();
    let shown = #{};
    for i in 0..docs.len() {
        let id = docs[i][0];
        let found = this.db.evidence[id];
        shown["e_" + id] = if found == () { "" } else { found };
        shown["b" + i] = if found == () { "To do" } else { "Done" };
        if found != () { ready += 1; }
        flags.push(["e" + i, if found == () { 0.0 } else { 1.0 }]);
    }
    let all = checks.len() + docs.len();
    shown.message = this.message;
    shown.q_note = questions[this.kind];
    shown.q_amount = amounts[this.kind];
    shown.unit = unit;
    shown.save = "Save " + kind;
    shown.hint = hint;
    shown.t_harvest = "" + total_kg + " kg";
    shown.t_spray = "" + sprays;
    shown.t_work = "" + hours + " h";
    shown.t_cost = "" + spent + " RSD";
    shown.ready = "" + ready + " of " + all + " ready";
    shown.adviser_now = if this.db.adviser == "" { "not named yet" } else { this.db.adviser };
    shown.n_plot = "" + this.db.plots.len();
    shown.n_crop = "" + this.db.crops.len();
    shown.n_person = "" + this.db.people.len();
    shown.n_machine = "" + this.db.machines.len();
    cmd("SetRuntimeUiFormValues", #{form_id: "farm", values: shown});
    let open = switch this.adding { "plot" => 1, "crop" => 2, "person" => 3, "machine" => 4, "adviser" => 5, _ => 0 };
    cmd("SetPorts", #{target: find_path("/World/SetupPanel"), producer_id: 3, writes: [["adding", open.to_float()]]});

    let examples = 0.0;
    for e in this.db.entries { if e.example == true { examples = 1.0; } }
    for x in this.db.plots { if x.example == true { examples = 1.0; } }
    cmd("SetPorts", #{target: find_path("/World/LogPanel"), producer_id: 3, writes: [
        ["kind", this.kind.to_float()], ["count", this.db.entries.len().to_float()], ["examples", examples],
        ["deleted", if this.trash == () { 0.0 } else { 1.0 }], ["warn", if this.warn { 1.0 } else { 0.0 }]]});
    flags.push(["share", ready.to_float() / all.to_float()]);
    cmd("SetPorts", #{target: find_path("/World/AuditPanel"), producer_id: 3, writes: flags});
}

// ---------------------------------------------------------------- overview
const RED = "#c93c3c";
const AMBER = "#d98c1f";
const GREEN = "#1a9d5c";

fn percent(part, whole) {
    if whole <= 0.0 || part <= 0.0 { return "0%"; }
    let p = (part * 100.0 / whole).to_int();
    "" + (if p > 100 { 100 } else { p }) + "%"
}

fn one_decimal(x) { round(x * 10.0) / 10.0 }

// What is known about one block, from the work log.
fn block_facts(plot_id) {
    let out = #{spray: (), work: (), water: 0.0, kg: 0.0};
    for e in this.db.entries {
        if e.plot_id != plot_id { continue; }
        if e.kind == "Spray" { out.spray = e; }
        if e.kind == "Work" || e.kind == "Fertilise" { out.work = e; }
        if e.kind == "Water" { out.water += e.amount; }
        if e.kind == "Harvest" { out.kg += e.amount; }
    }
    out
}

fn expiry_of(product_id) {
    let expiry = "";
    for r in this.db.receipts {
        if r.product == product_id && r.expiry != "" && (expiry == "" || r.expiry < expiry) { expiry = r.expiry; }
    }
    expiry
}

fn todo(list, color, title, detail, place) {
    let button = switch place {
        "twin/log" => "Farm log", "twin/store" => "Warehouse", "twin/audit" => "Audit", _ => "Farm setup",
    };
    list.push(#{key: "t" + list.len(), color: color, title: title, detail: detail, place: place, button: button});
    list
}

fn publish_overview() {
    let today = this.today();
    let now = this.day_no(today);
    let urgent = [];
    let soon = [];

    let areas = [];
    let blocks = [];
    let total_area = 0.0;
    let best = 0.0;
    for x in this.db.plots {
        total_area += x.area;
        let kg = this.block_facts(x.id).kg;
        if kg > best { best = kg; }
    }
    for x in this.db.plots {
        let facts = this.block_facts(x.id);
        let free_on = this.blocked_until(x.id, today);
        let state = "Free to harvest";
        let color = GREEN;
        if free_on != "" {
            let left = this.day_no(free_on) - now;
            state = "Wait " + left + (if left == 1 { " day" } else { " days" });
            color = RED;
            urgent = this.todo(urgent, RED, x.name + ": do not harvest yet", "Preharvest interval ends " + free_on, "twin/log");
        }
        let crop = this.crop_label(x.crop);
        areas.push(#{key: x.id, name: x.name, crop: crop, area: "" + x.area + " ha", state: state, color: color,
            share: "" + x.area});
        let spray = if facts.spray == () { "No spray recorded" } else { "Sprayed " + facts.spray.date + " · " + facts.spray.product };
        let work = if facts.work == () { "No work recorded" } else {
            "Last work " + facts.work.date + " · " + (if facts.work.kind == "Fertilise" { facts.work.product } else { facts.work.detail }) };
        let harvest = "Nothing harvested yet";
        if facts.kg > 0.0 {
            harvest = "Harvest " + this.one_decimal(facts.kg) + " kg";
            if x.area > 0.0 { harvest += " · " + (facts.kg / x.area).to_int() + " kg/ha"; }
        }
        blocks.push(#{key: x.id, name: x.name, crop: crop + " · " + x.area + " ha", state: state, color: color,
            spray: spray, work: work, water: "Water recorded " + this.one_decimal(facts.water) + " mm",
            harvest: harvest, fill: this.percent(facts.kg, best)});
    }

    let bars = [];
    let low = 0;
    for x in this.db.products {
        let have = this.stock(x.id);
        let got = this.received(x.id);
        let expiry = this.expiry_of(x.id);
        let color = GREEN;
        let note = if got > 0.0 { "of " + this.one_decimal(got) + " " + x.unit + " delivered" } else { "no delivery recorded" };
        if have < 0.0 {
            color = RED;
            urgent = this.todo(urgent, RED, x.name + ": more used than delivered", "Record the delivery", "twin/store");
        } else if have < got * 0.2 || got <= 0.0 {
            color = AMBER;
            low += 1;
            soon = this.todo(soon, AMBER, x.name + " is running out", "" + have + " " + x.unit + " left", "twin/store");
        }
        if expiry != "" {
            note += " · expires " + expiry;
            let end = this.day_no(expiry);
            if now != () && end < now {
                color = RED;
                urgent = this.todo(urgent, RED, x.name + " has expired", "Expired " + expiry, "twin/store");
            } else if now != () && end - now <= 60 {
                soon = this.todo(soon, AMBER, x.name + " expires soon", "On " + expiry, "twin/store");
            }
        }
        bars.push(#{key: x.id, name: x.name, stock: "" + have + " " + x.unit, note: note, color: color,
            fill: this.percent(have, got)});
    }

    for m in this.db.machines {
        if m.sort != "Sprayer" && m.sort != "Backpack sprayer" { continue; }
        let day = this.day_no(m.checked);
        if day == () || now == () || now - day > 365 {
            soon = this.todo(soon, AMBER, m.name + " needs calibration",
                if m.checked == "" { "Never checked" } else { "Last checked " + m.checked }, "twin/setup");
        }
    }
    if this.db.plots.len() == 0 { soon = this.todo(soon, AMBER, "Add your blocks", "Nothing can be recorded for a block yet", "twin/setup"); }
    let ticked = 0;
    for item in this.storage_items() { if this.db.storage[item[0]] == true { ticked += 1; } }
    let points = this.storage_items().len();
    if ticked < points {
        soon = this.todo(soon, AMBER, "Pesticide store not confirmed", "" + (points - ticked) + " of " + points + " points open", "twin/store");
    }
    let missing = 0;
    for doc in this.documents() { if this.db.evidence[doc[0]] == () { missing += 1; } }
    if missing > 0 { soon = this.todo(soon, AMBER, "Documents missing for audit", "" + missing + " of " + this.documents().len(), "twin/audit"); }

    let list = urgent + soon;
    for i in 0..list.len() { list[i].key = "t" + i; }
    this.publish("farm-overview", "todo", list);
    this.publish("farm-overview", "areas", areas);
    this.publish("farm-overview", "blocks", blocks);
    this.publish("farm-overview", "bars", bars);
    cmd("SetRuntimeUiFormValues", #{form_id: "farm", values: #{
        ov_date: (if today == "" { "" } else { today + " · " }) + "from your records on this computer",
        ov_area: if blocks.len() == 0 { "No blocks yet" } else { "" + this.one_decimal(total_area) + " ha in " + blocks.len() + " blocks" },
        ov_products: "" + this.db.products.len(), ov_products_note: "" + low + " running low",
        ov_noblocks: if blocks.len() == 0 { "No blocks yet. Add them in Farm setup." } else { "" },
        ov_nostock: if bars.len() == 0 { "No products yet. Add them in the Warehouse." } else { "" }}});
}

// Sensor readings are shown only while the sensor is really answering.
fn publish_live() {
    let wind = find_path("/World/WindFeed");
    let soil = find_path("/World/SensorFeed");
    let out = #{ov_wind: "–", ov_wind_state: "Not connected", ov_soil: "–", ov_soil_state: "Not connected",
        ov_rain: "–", ov_rain_state: "Not connected"};
    if wind > 0 && get(wind, "valid") > 0.5 {
        out.ov_wind = "" + this.one_decimal(get(wind, "wind_speed")) + " m/s";
        let source = switch get(wind, "mode").to_int() { 1 => "Simulated", 3 => "Open-Meteo", _ => "Sensor" };
        out.ov_wind_state = source + if get(wind, "direction_enabled") > 0.5 { " · from " + get(wind, "wind_from_deg").to_int() + "°" } else { "" };
    }
    if soil > 0 && get(soil, "soil_valid") > 0.5 {
        out.ov_soil = "" + this.one_decimal(get(soil, "moist1_out")) + " · " + this.one_decimal(get(soil, "moist2_out"))
            + " · " + this.one_decimal(get(soil, "moist3_out")) + " %";
        out.ov_soil_state = if get(soil, "soil_sim_out") > 1.5 { "Open-Meteo · three layers" } else if get(soil, "soil_sim_out") > 0.5 { "Simulated · three layers" } else { "Live · three probes" };
    }
    if soil > 0 && get(soil, "rain_valid") > 0.5 {
        out.ov_rain = "" + this.one_decimal(get(soil, "rain_mm_out")) + " mm";
        out.ov_rain_state = if get(soil, "rain_sim_out") > 1.5 { "Open-Meteo · today" } else if get(soil, "rain_sim_out") > 0.5 { "Simulated · gauge total" } else { "Live · gauge total" };
    }
    if wind > 0 && get(wind, "speed_enabled") < 0.5 {
        out.ov_wind_state = "Speed off" + if get(wind, "direction_enabled") > 0.5 { " · from " + get(wind, "wind_from_deg").to_int() + "°" } else { "" };
    }
    cmd("SetRuntimeUiFormValues", #{form_id: "farm", values: out});
}

fn on_tick(me, ctx) {
    this.clock += dt();
    if this.clock < 1.0 { return; }
    this.clock = 0.0;
    this.publish_live();
}

// ---------------------------------------------------------------- advisor copy
fn export_copy(costs) {
    let nl = "\n";
    let out = "# Farm record for the advisor" + nl + nl;
    out += "Prepared from the Soil King log. This is not a certificate; the advisor or certification body confirms the checklist." + nl;
    out += nl + "## Documents" + nl + nl;
    for item in this.documents() {
        let found = this.db.evidence[item[0]];
        out += "- " + item[1] + ": " + (if found == () { "MISSING" } else { found }) + nl;
    }
    out += nl + "## Checks from the records" + nl + nl;
    for c in this.checks() { out += "- " + c.title + ": " + c.badge + " (" + c.note + ")" + nl; }
    out += nl + "## Blocks" + nl + nl;
    for x in this.db.plots {
        out += "- " + x.name + ": " + x.area + " ha, " + this.crop_label(x.crop) + (if x.spot == "" { "" } else { ", " + x.spot }) + nl;
    }
    out += nl + "## Warehouse" + nl + nl + "| Product | Kind | Active ingredient | In stock |" + nl + "| --- | --- | --- | --- |" + nl;
    for x in this.db.products {
        out += "| " + x.name + " | " + x.sort + " | " + x.ingredient + " | " + this.stock(x.id) + " " + x.unit + " |" + nl;
    }
    out += nl + "## Deliveries" + nl + nl;
    for r in this.db.receipts {
        let p = this.find_by(this.db.products, r.product);
        if p == () { continue; }
        out += "- " + r.date + ": " + r.qty + " " + p.unit + " " + p.name + ", invoice " + r.invoice + ", " + r.supplier + nl;
    }
    out += nl + "Person responsible for treatment decisions: " + this.db.adviser + nl;
    out += nl + "## Work log" + nl + nl;
    out += "| Date | Activity | Block and crop | Product and ingredient | Amount | PHI days | Reason | Applicator | Machine | Weather | Lot |" + nl;
    out += "| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |" + nl;
    for e in this.db.entries {
        if !costs && (e.kind == "Cost" || e.kind == "Work") { continue; }
        let kind = if e.example == true { e.kind + " (EXAMPLE)" } else { e.kind };
        let cells = [e.date, kind, e.plot + " " + e.crop, e.product + " " + e.ingredient,
            "" + e.amount + " " + this.unit_of(e), if e.phi == () { "" } else { "" + e.phi },
            e.detail, e.person, e.machine, e.weather, e.lot];
        out += "|";
        for cell in cells { out += " " + cell + " |"; }
        out += nl;
    }
    out += nl + (if costs { "Costs and labour are included." } else { "Costs and labour are left out." }) + nl;
    // An empty path opens the save dialog, so the farmer chooses where the copy goes.
    let done = cmd("ExportText", #{suggested_name: "advisor-copy.md", content: out, path: ""});
    this.message = if done.ok == true { "Choose where to save the file." } else { "Could not make the copy: " + done.error };
    this.render(#{});
}
