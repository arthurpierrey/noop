"""The app is displayed as Snoop: see Tools/snoop_display_name.py."""
import json
import unittest

import snoop_display_name as names


class DisplayNameTests(unittest.TestCase):
    def test_catalogues_say_snoop(self):
        for name in names.CATALOGS:
            text = (names.ROOT / name).read_text(encoding="utf-8")
            with self.subTest(name):
                self.assertEqual(names.apply(text)[1], 0, "run python3 Tools/snoop_display_name.py")

    def test_renames_values_and_adds_english_but_keeps_keys(self):
        text = json.dumps({"strings": {"Open NOOP": {"localizations": {"fr": {"stringUnit": {"value": "Ouvrir NOOP"}}}},
                                       "NOOP": {}}})
        strings = json.loads(names.apply(text)[0])["strings"]
        self.assertEqual(strings["Open NOOP"]["localizations"]["fr"]["stringUnit"]["value"], "Ouvrir Snoop")
        self.assertEqual(strings["Open NOOP"]["localizations"]["en"]["stringUnit"]["value"], "Open Snoop")
        self.assertEqual(strings["NOOP"]["localizations"]["en"]["stringUnit"]["value"], "Snoop")

    def test_upstream_releases_stay_noop(self):
        text = json.dumps({"strings": {"NOOP %@ is available": {}}})
        self.assertEqual(names.apply(text), (text, 0))


if __name__ == "__main__":
    unittest.main()
