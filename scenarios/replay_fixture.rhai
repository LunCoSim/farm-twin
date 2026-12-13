// Generated from fixtures/probe/scenarios.json by scripts/build_replay_fixture.py.
fn configuration() {
    #{ interval: 0.45, water_after: 4,
       source_time: 1786442400.0 }
}

fn samples(name) {
    switch name {
        "wetting" => [690, 686, 685, 687, 646, 610, 570, 525, 503, 500, 498, 490, 486, 484],
        "missed" => [690, 686, 685, 687, 689, 691, 688, 686, 683, 683, 681, 683, 681, 684],
        "stale" => [690, 686, 685, 687, 689],
        _ => ()
    }
}
