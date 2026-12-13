import copy
import json
import math
import os
import unittest
from pathlib import Path

from soil_water import balance, storage_limits, validate_profile
from runtime import LunCoSim

PORT = os.environ.get("SOIL_KING_TEST_PORT")


class SoilWaterTest(unittest.TestCase):
    def setUp(self):
        root = Path(__file__).resolve().parents[1]
        self.manifest = json.loads((root / "data/earth/sources.json").read_text())
        self.profile = self.manifest["soil_water"]

    def test_local_capacity_from_all_three_depths(self):
        field_capacity, wilting_point = storage_limits(self.profile)
        self.assertAlmostEqual(field_capacity, 93.25)
        self.assertAlmostEqual(wilting_point, 62.05)
        self.assertAlmostEqual(field_capacity - wilting_point, 31.2)

    @unittest.skipUnless(PORT, "Set SOIL_KING_TEST_PORT to exercise the native Rhai solver")
    def test_conservation_drainage_and_limited_et(self):
        inputs = [
            {"date": "2026-08-10", "rain_mm": 20, "runoff_mm": 1, "net_irrigation_mm": 5, "crop_et_mm": 2},
            {"date": "2026-08-11", "rain_mm": 0, "runoff_mm": 0, "net_irrigation_mm": 0, "crop_et_mm": 50},
        ]
        storage = 0.27 * 300
        result = balance(LunCoSim(int(PORT)), self.profile, 0.27, inputs)
        for given, day in zip(inputs, result["days"]):
            incoming = given["rain_mm"] - given["runoff_mm"] + given["net_irrigation_mm"]
            self.assertAlmostEqual(storage + incoming,
                                   day["storage_mm"] + day["used_et_mm"] + day["deep_percolation_mm"])
            storage = day["storage_mm"]
        self.assertAlmostEqual(result["days"][0]["deep_percolation_mm"], 9.75)
        self.assertAlmostEqual(result["days"][1]["unmet_et_mm"], 18.8)
        self.assertAlmostEqual(result["days"][1]["available_water_mm"], 0)

    @unittest.skipUnless(PORT, "Set SOIL_KING_TEST_PORT to exercise native drip calculations")
    def test_emitter_volume_and_missed_section(self):
        source = Path(__file__).resolve().parents[1] / "scenarios/drip.rhai"
        code = source.read_text() + """
for input in [[0.0,2.0,31.2],[15.0,0.0,31.2],[3.0,2.0,31.2],
              [15.0,2.0,31.2],[15.0,2.0,62.4],[15.0,2.0,-1.0]] {
    print(bulb(input[0], input[1], input[2]));
}
for missed in [true,false] {
    let middle = 0;
    for item in section(15.0,31.2,missed) {
        if item.key.starts_with("soil1_") { middle += 1; }
    }
    print(middle);
}
"""
        result = LunCoSim(int(PORT)).command("RunRhai", code=code)
        start, blocked, early, end, moist_capacity, fallback, dry_rows, wet_rows = [
            json.loads(line) for line in result["stdout"].splitlines()]
        self.assertEqual(start, [0, 0])
        self.assertEqual(blocked, start)
        self.assertEqual(dry_rows, 0)
        self.assertGreater(wet_rows, 0)
        self.assertLess(early[0], end[0])
        self.assertLess(moist_capacity[0], end[0])
        for (radius, depth), deficit, litres in [
                (early, .052, .1), (end, .052, .5), (moist_capacity, .104, .5), (fallback, .05, .5)]:
            self.assertAlmostEqual(2 * math.pi / 3 * radius**2 * depth * deficit * 1000, litres)

    def test_missing_soil_retention_is_unavailable(self):
        profile = copy.deepcopy(self.profile)
        profile["layers"][0]["at_33_kpa"] = None
        self.assertIsNone(storage_limits(profile))
        with self.assertRaisesRegex(ValueError, "complete ordered"):
            balance(None, profile, 0.27, [])

    def test_retention_profile_cannot_follow_a_different_probe(self):
        self.assertEqual(validate_profile(self.profile, self.manifest), self.profile)
        shifted = copy.deepcopy(self.profile)
        shifted["sample_lon_lat"][0] += 0.001
        with self.assertRaisesRegex(ValueError, "primary probe position"):
            validate_profile(shifted, self.manifest)


if __name__ == "__main__":
    unittest.main()
