// @timing presentation
// Turns the propellers of the field drone at a rate that follows each motor's RPM.
// Shown at about a twentieth of the real speed, which a screen can draw without strobing.

const DRONE = "/World/Drone";
const PROPS = [["PropFL", "rpm_fl", 1.0], ["PropFR", "rpm_fr", -1.0], ["PropRL", "rpm_rl", -1.0], ["PropRR", "rpm_rr", 1.0]];
const RAD_PER_RPM = 0.00025;   // per drawn frame

fn q_mul(a, b) {
    [a[3]*b[0] + a[0]*b[3] + a[1]*b[2] - a[2]*b[1],
     a[3]*b[1] - a[0]*b[2] + a[1]*b[3] + a[2]*b[0],
     a[3]*b[2] + a[0]*b[1] - a[1]*b[0] + a[2]*b[3],
     a[3]*b[3] - a[0]*b[0] - a[1]*b[1] - a[2]*b[2]]
}

fn simulation_dependencies(me, ctx) {
    let ids = [find_path(DRONE), find_path(DRONE + "/Power")];
    let props = [];
    for p in PROPS { props.push(find_path(DRONE + "/" + p[0])); }
    let gimbal = find_path(DRONE + "/Gimbal");
    #{modelica_entities: ids, entity_reads: ids + props + [gimbal], entity_writes: props + [gimbal], query_reads: [], required_inputs: []}
}

fn on_start(me, ctx) { this.angle = [0.0, 0.0, 0.0, 0.0]; }

fn spin(me) {
    let drone = find_path(DRONE);
    let power = find_path(DRONE + "/Power");
    let x = get(drone, "quat_x");
    let y = get(drone, "quat_y");
    let z = get(drone, "quat_z");
    let w = get(drone, "quat_w");
    if w == () { return; }
    // drone orientation * pan about its up axis * tilt about the camera's side axis
    let pan = get(drone, "cam_pan");
    let tilt = get(drone, "cam_tilt");
    if pan != () && tilt != () {
        let turn = q_mul([0.0, sin(pan / 2.0), 0.0, cos(pan / 2.0)], [sin(tilt / 2.0), 0.0, 0.0, cos(tilt / 2.0)]);
        set_world_rotation(find_path(DRONE + "/Gimbal"), q_mul([x, y, z, w], turn));
    }
    for i in 0..4 {
        let rpm = get(power, PROPS[i][1]);
        if rpm == () || rpm < 1.0 { continue; }
        this.angle[i] += PROPS[i][2] * rpm * RAD_PER_RPM;
        let s = sin(this.angle[i] / 2.0);
        let c = cos(this.angle[i] / 2.0);
        // drone orientation * turn about the drone's own up axis
        set_world_rotation(find_path(DRONE + "/" + PROPS[i][0]), [x * c - z * s, y * c + w * s, z * c + x * s, w * c - y * s]);
    }
}

fn never(me) { false }
fn task(me, ctx) { forever(step(Fn("spin"), Fn("never"))) }
