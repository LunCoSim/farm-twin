// The buttons on the drone's card. Camera view opens the front camera in its own
// window. Position hold, on: the flight controller holds
// its ground speed against the wind; off, the wind carries the drone.
const DRONE = "/World/Drone";

fn simulation_dependencies(me, ctx) {
    let drone = find_path(DRONE);
    #{modelica_entities: [drone], entity_reads: [drone], entity_writes: [drone],
      query_reads: [], required_inputs: []}
}

fn on_start(me, ctx) { subscribe("runtime.ui.action"); }

fn on_event(me, evt, ctx) {
    if evt.value.action == "soil_king.camera" {
        let shown = cmd("SetCameraFeed", #{source: find_path(DRONE + "/Gimbal/FrontCamera"),
            label: "Drone front camera", width: 640, height: 360});
        if shown.ok != true { debug("SOIL_KING drone camera: " + shown); }
        return;
    }
    if evt.value.action != "soil_king.hold" { return; }
    let drone = find_path(DRONE);
    let next = if get(drone, "holding") > 0.5 { 0.0 } else { 1.0 };
    let applied = cmd("SetPorts", #{target: drone, producer_id: 2, writes: [["position_hold", next]]});
    if applied.ok != true { debug("SOIL_KING position hold: " + applied); }
}
