// Soil King's screens. The left menu moves between the farm pages, so the title bar shows only one
// of them, as "Dashboard", followed by LunCoSim's Analyze and Lunica workbenches for the models.
// The workbench hides its own copies of those two here, so the farm declares them.
fn has_panel(facts, id) {
    for panel in facts.panels { if panel.id == id { return true; } }
    false
}

fn workbenches(facts) {
    let result = [];
    if has_panel(facts, "telemetry_browser") {
        let analysis = #{
            id: "analysis", title: "↗ Analyze", interaction: "editor", revision: 1, scene_visible: true,
            description: "Compare signals in graphs. Check or drag a signal into the plot.",
            left: ["telemetry_browser"],
        };
        if has_panel(facts, "workbench::viewport") { analysis.center = ["workbench::viewport"]; }
        if has_panel(facts, "entity_list") { analysis.left_bottom = ["entity_list"]; }
        if has_panel(facts, "port_inspector") { analysis.right = ["port_inspector"]; }
        for panel in facts.instance_panels {
            if panel.id == "modelica_plot" && panel.canonical_instance != () {
                analysis.instances = [#{kind: panel.id, instance: panel.canonical_instance, slot: "bottom"}];
            }
        }
        result.push(analysis);
    }
    if has_panel(facts, "lunco.workbench.twin_browser") && "modelica_model_view" in facts.instance_kinds {
        let lunica = #{
            id: "lunica", title: "∿ Lunica", interaction: "editor", revision: 1,
            description: "Browse the farm's Modelica models on the left and edit the chosen one in the centre.",
            left: ["lunco.workbench.twin_browser"],
        };
        if has_panel(facts, "modelica_component_palette") { lunica.left_bottom = ["modelica_component_palette"]; }
        if has_panel(facts, "modelica_diagram_inspector") { lunica.right = ["modelica_diagram_inspector"]; }
        if has_panel(facts, "modelica_workspace") { lunica.center = ["modelica_workspace"]; }
        result.push(lunica);
    }
    result
}

fn assemble(facts) {
    let farm = [#{
        id: "sensors", visible: false, title: "Sensors", interaction: "simulation", revision: 5,
        description: "Live readings and the last minute of the soil, wind, rain and light sensors.",
    }, #{
        id: "data", visible: false, title: "Data", interaction: "simulation", revision: 1,
        description: "Which data Soil King uses and how each source is connected.",
    }, #{
        id: "overview", title: "Dashboard", interaction: "simulation", revision: 1,
        description: "Blocks, warehouse and what needs attention today.",
    }, #{
        id: "log", visible: false, title: "Farm log", interaction: "simulation", revision: 1,
        description: "Record work, sprays, watering, harvest and costs. Kept on this computer.",
    }, #{
        id: "store", visible: false, title: "Warehouse", interaction: "simulation", revision: 1,
        description: "Pesticides and fertilisers in stock, deliveries and the storage check.",
    }, #{
        id: "setup", visible: false, title: "Farm setup", interaction: "simulation", revision: 1,
        description: "Blocks, crops, people and machines.",
    }, #{
        id: "audit", visible: false, title: "Audit", interaction: "simulation", revision: 1,
        description: "Evidence a certification audit asks for, and the advisor copy.",
    }, #{
        id: "datasets", visible: false, title: "Field data", interaction: "simulation", revision: 1,
        description: "Satellite greenness, weather and soil of the field through the season.",
    }];
    // A farm page is a presentation: it is rebuilt each time, so a model left open in Lunica is
    // never revived on top of it.
    for i in 0..farm.len() { farm[i].restore = false; }
    farm + workbenches(facts)
}
