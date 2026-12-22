# Rules for changing this twin

For anyone, human or agent, who changes the code. To adapt the twin to another field, start from [`skills/farm-intake`](skills/farm-intake/SKILL.md) instead.

Paths starting with `lunco-sim/` are in a [LunCoSim](https://github.com/LunCoSim/lunco-sim) checkout. Read `lunco-sim/skills/START-HERE.md` first; it leads to the skill for each job.

## Who owns what

| Thing | Owner | LunCoSim skill |
| --- | --- | --- |
| Physical models and anything that steps through time: soil water, wetting, sensors, motors | Modelica, `models/` | `lunco-sim/skills/author-modelica-system/SKILL.md`, `lunco-sim/skills/run-modelica/SKILL.md` |
| Parts, positions, wires between models | USD, `scene/` | `lunco-sim/skills/build-usd-scene/SKILL.md` |
| Sequence, choices, records, text formatting | Rhai, `scenarios/` | `lunco-sim/skills/author-scenario/SKILL.md` |
| Screens | HTML and CSS, `ui/` | `lunco-sim/skills/runtime-ui/SKILL.md` |
| Not sure | | `lunco-sim/skills/rust-rhai-modelica-boundary/SKILL.md` |

## Rules

1. **Physics is Modelica.** A new soil, water or machine calculation is a Modelica model. Rhai and Python never hold a physical equation.
2. **Screens only show.** No physical calculation in `ui/`, and no Modelica model that exists only to feed a screen.
3. **One owner per quantity.** Read the owner's output. Never write the same equation a second time.
4. **Say where a value comes from.** Simulated, recorded and measured values stay labelled as such, on screen and in the data.
5. **Data comes through LunCoSim datasets** ([`Assets.toml`](Assets.toml)), not a download script. A host the scripts reach at run time is listed under `[network]` in [`twin.toml`](twin.toml).
6. **Missing in LunCoSim? Ask for it there.** Open a linked LunCoSim task. Do not build a workaround here.
7. **Done means tested.** A feature has a case under `[verification]` in `twin.toml`, with something it must catch. `luncosim test-twin --twin .` passes. No test is skipped or needs an environment variable.

Older code still breaks rules 1 to 3: `scenarios/soil_water.rhai`, `scenarios/drip.rhai`, part of `ui/dashboard.rhai` and `models/panels/`. It is waiting for the LunCoSim soil package and screen state. Do not copy it as a pattern or add to it.

## Screens

- **Never scale the interface.** Text stays crisp; lay out with sizes and reflow.
- **Use real elements:** line charts, tables, dropdowns. No dock strips.
- **Use farmers' words.** Not "emitter", "assumed", "Source:" or "(example)".
- **Real data first:** the sensor, then an online service, then a simulation. Show which one it is and when it was fetched.
- **The screen explains itself, and every button works.**

## Working here

- `main` is the only version. No pitch copies or long-lived branches.
- `.lunco/` holds the farmer's own records. Never commit it, and never let a test write to `farm-log.json`.
- In a script's `simulation_dependencies`, leave out prims that `find_path` did not find. One unknown id makes LunCoSim reject the whole script.
