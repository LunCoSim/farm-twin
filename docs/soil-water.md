# Soil water in Soil King

The **Probe 1 response** plot uses the same calibrated index samples as the irrigation verdict. It marks the baseline, watering event and rise goal computed for that check. The source label distinguishes synthetic replay, recorded, bench and field readings. The index ranges from 0 to 100. Reporting water by volume requires a volumetric calibration for the installed sensor and soil.

## Estimated water storage

The field context shows the estimated plant-available water capacity in the upper 30 cm. SoilGrids provides mean volumetric retention at 33 and 1500 kPa for the 0–5, 5–15 and 15–30 cm layers near the primary probe. Soil King uses these as proxies for field capacity and wilting point. Multiplying each retention difference by the layer thickness in millimeters and summing gives **31.2 mm** at the example Čenej pin. The data are modeled at 250 m resolution. An unavailable or physically inconsistent profile displays as unavailable. [SoilGrids documentation](https://docs.isric.org/globaldata/soilgrids/SoilGrids_faqs_01.html) · [Field values](../data/earth/sources.json) · [FAO-56 soil water balance](https://www.fao.org/4/X0490E/x0490e0e.htm)

## Daily water balance

For the same upper-soil profile, the Twin’s Rhai water balance estimates storage through time using calibrated initial volumetric water content and daily rainfall, runoff, net infiltrated irrigation, crop evapotranspiration and optional capillary rise. All daily fluxes use millimeters. The calculation accounts for drainage above field capacity within the day and limits uptake at wilting point, reporting the unmet evapotranspiration demand. Crop evapotranspiration should come from observations or a crop model. Reference ET needs a crop coefficient and any applicable stress adjustment before it is used as crop ET.

With the LunCoSim authoring session running, this command sends the inputs to its Rhai runtime:

```sh
python scripts/soil_water.py data/earth/sources.json daily-inputs.json --initial-vwc 0.27 --port 4317
```

The command illustrates the input format with a starting water content of 0.27 m³/m³. Replace it with the calibrated, depth-averaged observation for the modeled layer. Each JSON row uses `date` (ISO calendar date), `rain_mm`, `runoff_mm`, `net_irrigation_mm`, `crop_et_mm` and, if available, `capillary_rise_mm`. Record how each input was measured or estimated.

To show the dated estimate in the field context panel, add `--soil-water-forcing daily-inputs.json --initial-vwc 0.27` when [authoring the scene](rebuild.md). For another field, supply `--soil-water-profile profile.json` with the same schema as the example manifest’s `soil_water` object, sampled at that field’s primary probe. The bundled retention data are cached for offline use. Native fetching and sampling of new profiles is tracked as follow-up work. The panel shows the estimated capacity alone until a calibrated starting reading and daily inputs are available. The modeled estimate has its own date, and the probe verdict uses the admitted probe readings.

Use field measurements to check the estimated profile and water balance. The model is a daily storage estimate for the upper 30 cm. The Twin’s animated blue grid illustrates wetting progression. Predicting the position and time of a wetting front would also require measured emitter flow, installation depth, soil hydraulic conductivity and wetting traces.

## Drip replay

The **Wetting** and **Missed** buttons run a 15-minute illustrative irrigation event in six simulation seconds. Pause and jump to 3, 6, 9, 12 or 15 minutes. The independent four-second sensor check continues while playback is paused. **Stale** clears the animation.

- **Field view.** The authoring tool aligns laterals with the long axis of the field. It assigns each cell's representative point to the nearest idealized 75 cm row and 50 cm emitter station. From the local northeast supply corner, startup takes header distance divided by 1.2 m/s plus lateral distance divided by 0.38 m/s. Both speeds and the entire layout are assumptions. Cyan marks new supply and blue marks earlier supply. Each 45-second interval appears at its end. Cells beyond 15 minutes remain uncolored. Orange marks a coarse inspection area within 18 m of the pin, including intersecting cells. Its extent is a display aid.
- **Row section.** LunCoSim runs [drip.rhai](../scenarios/drip.rhai) for two representative drippers, one beside each probe, starting at local supply. At 2 L/h each working outlet supplies 0.5 L in 15 minutes. The dripper next to Probe 1 has zero flow in **Missed**. Each bulb is a half ellipsoid with depth 1.2 times its radius. The assumed volumetric deficit is half the available water capacity divided by 300 mm. Missing retention uses an explicitly labeled 0.05 fallback. Water volume in cubic metres equals (2π/3) × radius² × depth × deficit. The drawing clips at half the 50 cm pitch and 30 cm depth. It assumes uniform storage, no loss, and independent outlets.
- **Limits.** The [drip wetting literature](https://doi.org/10.1007/s00271-009-0205-9) relates applied volume and moisture change to wetted dimensions. The shape ratio and startup speeds here are demonstration choices. At Čenej, 31.2 mm of modeled capacity gives a 0.052 deficit, 15.6 cm radius and 18.8 cm depth after 15 minutes. Measure the hydraulic properties and actual discharge before predicting field coverage. Only the probe samples determine the verdict. The illustrative event never enters the daily water budget.
