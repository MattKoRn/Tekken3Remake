"""ROM discovery regressions; no copyrighted game data required."""

import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from disc_discovery import candidates, discover


class DiscoveryTests(unittest.TestCase):
    def test_arbitrary_names_and_fallback(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            nested = root / "random folder"
            nested.mkdir()
            bad = root / "Tekken 3.cue"
            good = nested / "My Disc 01 日本語.ISO"
            audio = root / "track.bin"
            for path in (bad, good, audio):
                path.touch()
            (root / "ignore.txt").touch()
            calls = []

            def probe(path):
                calls.append(path)
                if path != good:
                    raise ValueError("not a supported disc")
                return path

            self.assertEqual(discover(root, probe, ()), good)
            self.assertEqual(calls, [bad, good])
            self.assertEqual(candidates(root), [bad, good, audio])

    def test_arbitrary_bin_name(self):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / "12345.BIN"
            path.touch()
            self.assertEqual(discover(path.parent, lambda p: p, ()), path)

    def test_empty_and_invalid(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            with self.assertRaisesRegex(ValueError, "No CUE"):
                discover(root, lambda p: p, ())
            (root / "other.iso").touch()

            def invalid(path):
                raise ValueError("unsupported")

            with self.assertRaisesRegex(ValueError, "No supported Tekken 3"):
                discover(root, invalid, ())


if __name__ == "__main__":
    unittest.main()
