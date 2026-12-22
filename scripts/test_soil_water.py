"""Offline checks of the soil profile. The balance itself runs in LunCoSim: the
SoilKing::WaterIsConserved case in twin.toml."""
import copy
import json
import unittest
from pathlib import Path

from soil_water import balance, storage_limits, validate_profile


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
