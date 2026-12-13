"""Offline checks for the Čenej yard and low-detail scenery.

uv run --with shapely python scripts/test_farmyard.py
"""
import json
import re
import unittest
from pathlib import Path

from shapely.geometry import Point, Polygon, box

import cenej
import place_homestead
import tractor_model
from author_colliders import Recorder
from surroundings_scene import Surroundings

ROOT = Path(__file__).resolve().parents[1]


class YardTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.manifest = json.loads((ROOT / "data/earth/sources.json").read_text(encoding="utf-8"))
        cls.source = json.loads((ROOT / cls.manifest["surroundings"]["file"]).read_text(encoding="utf-8"))
        cls.sites = cenej.placements(cls.source)

    def test_footprints(self):
        buildings = self.source["buildings"]
        self.assertEqual(len({b["osm_way"] for b in buildings}), len(buildings))
        house = next(b for b in buildings if b["osm_way"] == cenej.HOUSE)
        placement = self.sites[cenej.HOUSE]
        self.assertLess(Point(placement.x, placement.z).distance(Polygon(house["rings"][0]).centroid), .001)

    def test_homestead_beside_the_field(self):
        field = Polygon(self.manifest["field_ring_local_xz_m"])
        for name, placement in self.sites.items():
            self.assertLess(field.distance(Point(placement.x, placement.z)), 40, name)
            self.assertFalse(field.contains(Point(placement.x, placement.z)), name)

    def test_parking_clearance(self):
        x, z = cenej.TRACTOR
        clearance = box(x-1.6, z-2.5, x+1.6, z+2.5)
        for b in self.source["buildings"]:
            self.assertFalse(Polygon(b["rings"][0]).intersects(clearance))
        recorder = Recorder(self.manifest["field_ring_local_xz_m"])
        recorder.mapped_yard(self.sites)
        self.assertEqual(sum(n == "Silo" for n, *_ in recorder.solids), len(cenej.BINS))
        for name, shape, size, (cx, _, cz), _ in recorder.solids:
            radius = size[0] if shape == "Cylinder" else max(size[0], size[2])/2
            self.assertGreater(clearance.distance(Point(cx, cz)), radius, name)

    def test_sensors_ride_on_the_barn(self):
        """Fails if the barn moved and scripts/place_homestead.py was not run."""
        layer = (ROOT / "scene/renke.usda").read_text(encoding="utf-8")
        for name, position in place_homestead.barn_points(self.manifest).items():
            authored = layer.split(f'def Xform "{name}"', 1)[1].split("xformOp:translate = (", 1)[1]
            for got, want in zip(authored.split(")", 1)[0].split(","), position):
                self.assertAlmostEqual(float(got), want, delta=.01, msg=name)

    def test_screen_inputs_are_declared(self):
        """An undeclared USD input on a screen model stops the whole simulation."""
        layer = (ROOT / "scene/renke.usda").read_text(encoding="utf-8")
        for model in ("DataPanel", "WindFeed", "SetupPanel"):
            block = layer.split(f'def Scope "{model}"', 1)[1].split("\n    def ", 1)[0]
            declared = (ROOT / "models" / ("sensors" if model == "WindFeed" else "panels") / f"{model}.mo").read_text(encoding="utf-8")
            lines = "".join(line for line in declared.splitlines() if line.strip().startswith("input"))
            inputs = re.findall(r"(\w+)(?:\([^)]*\))? = ", lines)
            for name in re.findall(r"custom double inputs:(\w+) =", block):
                self.assertIn(name, inputs, f"{model}.mo lacks input {name}")

    def test_display_wheels(self):
        model = tractor_model.Model()
        tractor_model.wheels(model)
        points = model.groups["Tread"][0]
        for side in (-1, 1):
            for end in (-1, 1):
                bottom = min(y for x, y, z in points if x*side > 0 and z*end > 0)
                self.assertAlmostEqual(bottom, -1.1, delta=.002)

    def test_scenery_budget(self):
        builder = Surroundings(self.source, mapped_yard=True)
        groups = builder.build()
        self.assertLess(sum(len(v) for v, _ in groups.values()), 180_000)
        self.assertLess(len(groups), 60)
        # Walls come in several tints, one material each.
        corners = {(x, z) for name, (vertices, _) in groups.items() if name.startswith("Wall") for x, _, z in vertices}
        for b in self.source["buildings"]:
            footprint = {tuple(p) for p in b["rings"][0]}
            self.assertEqual(footprint <= corners, b["osm_way"] not in self.sites)


if __name__ == "__main__":
    unittest.main()
