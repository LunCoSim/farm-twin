// Planning defaults from Purdue Extension AE-110, Table 1 (diesel Field Cultivate).
const US_GALLON_L = 3.785411784;
const ACRE_HA = 0.40468564224;
const BASELINE_L_PER_HA = 0.60 * US_GALLON_L / ACRE_HA;
const VARIATION = 0.50;

fn targets() {
    #{area: find_path("/World/CultivationPlan/AreaHa"), route: find_path("/World/CultivationPlan/Swaths")}
}

fn estimate(hectares) {
    let fuel = hectares * BASELINE_L_PER_HA;
    #{base: fuel, low: fuel * (1.0-VARIATION), high: fuel * (1.0+VARIATION), rate: BASELINE_L_PER_HA}
}
