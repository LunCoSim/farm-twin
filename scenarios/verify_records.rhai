// Verification `SoilKing::RecordsSurviveRestart`: what the farm log saved is there after the
// script starts again with empty memory. It uses its own documents, never the farmer's
// farm-log.json. A log started on an empty document must not see the records.
const TEST_KIND = "headless";
const DOCUMENT = "verification-records";
const EMPTY = "verification-empty";
const STEP_S = 1.5;

fn simulation_dependencies(me, ctx) {
    let hosts = [find_path("/World/Records"), find_path("/World/OtherRecords")];
    #{modelica_entities: [], entity_reads: hosts, entity_writes: hosts, query_reads: [], required_inputs: []}
}

fn on_start(me, ctx) {
    subscribe("twin.data");
    this.step = 0;
    this.elapsed = 0.0;
    this.done = false;
    this.stored = #{};
    this.checks = [];
    this.plot = "";
}

fn on_event(me, evt, ctx) {
    if evt.name == "twin.data" { this.stored[evt.value.name] = evt.value.data; }
}

fn start_log(host, document) {
    cmd("RunScenarioAsset", #{target: find_path(host), source_asset: "twin://" + twin_source_identity() + "/scenarios/farm_log.rhai",
        params: #{document: document}})
}

fn act(action, parameters) { emit("runtime.ui.action", #{action: action, parameters: parameters}); }

fn harvest(date, amount) {
    this.act("farm.add", #{fields: #{date: date, amount: amount, note: ""}});
}

fn load(name) { cmd("LoadTwinData", #{name: name}); }

fn count(document, list) {
    let data = this.stored[document];
    if data == () || data[list] == () { 0 } else { data[list].len() }
}

fn check(ok, text) { this.checks.push(t_true(ok, text)); }

fn on_tick(me, ctx) {
    if this.done { return; }
    this.elapsed += dt();
    if this.elapsed < STEP_S * this.step.to_float() { return; }
    this.step += 1;
    switch this.step {
        1 => {
            for name in [DOCUMENT, EMPTY] { cmd("SaveTwinData", #{name: name, json: "{}"}); }
            this.check(this.start_log("/World/Records", DOCUMENT).ok, "the farm log starts");
        }
        2 => {
            this.act("farm.pick", #{slot: "crop", key: "i1"});
            this.act("farm.plot_add", #{fields: #{pl_name: "Block A", pl_area: "1.5", pl_where: ""}});
        }
        3 => { this.load(DOCUMENT); }
        4 => {
            this.check(this.count(DOCUMENT, "plots") == 1, "the block is saved");
            if this.count(DOCUMENT, "plots") == 1 { this.plot = this.stored[DOCUMENT].plots[0].id; }
            this.act("farm.kind", #{kind: "0"});
            this.act("farm.pick", #{slot: "plot", key: this.plot});
            this.harvest("2026-08-10", "120");
        }
        5 => {
            // The same script again on the same host: its memory is gone, only the file is left.
            this.check(this.start_log("/World/Records", DOCUMENT).ok, "the farm log restarts");
            this.check(this.start_log("/World/OtherRecords", EMPTY).ok, "a second log starts on an empty document");
        }
        6 => {
            this.act("farm.kind", #{kind: "0"});
            this.act("farm.pick", #{slot: "plot", key: this.plot});
            this.harvest("2026-08-11", "80");
        }
        7 => { this.load(DOCUMENT); this.load(EMPTY); }
        8 => {
            let amounts = [];
            if this.count(DOCUMENT, "entries") > 0 {
                for e in this.stored[DOCUMENT].entries { amounts.push(e.date + " " + e.amount.to_int()); }
            }
            amounts.sort();
            this.check(amounts == ["2026-08-10 120", "2026-08-11 80"],
                "the harvest from before the restart is kept beside the new one: " + amounts);
            this.check(this.count(DOCUMENT, "plots") == 1, "the block is kept once");
            this.check(this.count(EMPTY, "entries") == 0 && this.count(EMPTY, "crops") == 4,
                "a log on an empty document has no block to book a harvest on");
            this.done = true;
            for name in [DOCUMENT, EMPTY] { cmd("SaveTwinData", #{name: name, json: "{}"}); }
            report_verdict(this.checks, "FARM RECORDS", "SOIL_KING_RECORDS");
        }
    }
}
