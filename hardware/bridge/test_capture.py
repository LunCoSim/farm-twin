"""Input contract for the native probe replay adapter."""
import json
import unittest

from feed import ROOT, capture_events


class CaptureTest(unittest.TestCase):
    def setUp(self):
        self.field = json.loads((ROOT / "data/earth/sources.json").read_text(encoding="utf-8"))
        self.mark = "2026-08-11T10:00:02Z"
        self.rows = [dict(field_id=self.field["field_id"], probe_id=self.field["probes"][0]["id"],
                          raw_unit="ADC count", raw=685, mode="bench",
                          sample_utc=f"2026-08-11T10:00:{seconds}Z")
                     for seconds in ["00", "00.42", "01.25", "02", "04.8"]]

    def events(self):
        return capture_events(map(json.dumps, self.rows), self.field, self.mark)

    def test_gaps_bad_frame_and_simultaneous_watering(self):
        self.rows[-1]["raw"] = None
        events = self.events()
        self.assertIsNone(events[3][1])
        self.assertEqual(events[4][2], 685)
        self.assertEqual((events[-1][0] - events[-2][0]).total_seconds(), 2.8)
        self.assertIsNone(events[-1][2])

    def test_reject_wrong_source_units_and_clock(self):
        for key, value in [("field_id", "other"), ("probe_id", "unknown"), ("raw_unit", "%"),
                           ("mode", "synthetic"), ("raw", True), ("sample_utc", self.mark),
                           ("sample_utc", "2026-08-11T10:00:03")]:
            with self.subTest(key=key, value=value):
                old = self.rows[-1][key]
                self.rows[-1][key] = value
                with self.assertRaises(ValueError):
                    self.events()
                self.rows[-1][key] = old

    def test_mark_must_have_baseline_and_response(self):
        for second in ("01", "08"):
            self.mark = f"2026-08-11T10:00:{second}Z"
            with self.assertRaises(ValueError):
                self.events()


if __name__ == "__main__":
    unittest.main()
