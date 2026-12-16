import struct
import tempfile
import unittest
from pathlib import Path

import clover


class CloverTests(unittest.TestCase):
    def test_host_requires_all_exports(self):
        header = "X(SGOne) X(SGTwo)"
        exports = {"_SGOne", "_SGTwo", "_SGLyricsClipWriteStillBackdrop"}
        clover.check_host(header, exports)
        with self.assertRaisesRegex(ValueError, "SGTwo"):
            clover.check_host(header, exports - {"_SGTwo"})
        with self.assertRaisesRegex(ValueError, "SGLyricsClipWriteStillBackdrop"):
            clover.check_host(header, {"_SGOne", "_SGTwo", "_SGLyricsClipWriteBackdrop"})
        with self.assertRaisesRegex(ValueError, "shader library"):
            clover.check_host(header, exports | {"_SGShaderPortSections"})
        with self.assertRaisesRegex(ValueError, "required host API"):
            clover.check_host("", set())

    def test_pinned_patch_applied_without_mutating_other_files(self):
        with tempfile.TemporaryDirectory() as directory:
            src = Path(directory)
            (src / "render.txt").write_text("480x640\n")
            (src / "unchanged.txt").write_text("unchanged\n")
            patch = src / "test.patch"
            patch.write_text("--- a/render.txt\n+++ b/render.txt\n@@ -1 +1 @@\n-480x640\n+720x960\n")
            clover.apply_lockscreen_patch(src, patch)
            self.assertEqual((src / "render.txt").read_text(), "720x960\n")
            self.assertEqual((src / "unchanged.txt").read_text(), "unchanged\n")

    def test_companion_is_present_and_loaded_once(self):
        with tempfile.TemporaryDirectory() as directory:
            app = Path(directory)
            (app / "Frameworks").mkdir()
            with self.assertRaisesRegex(ValueError, "missing"):
                clover.verify(app)
            (app / "Frameworks/Shaders.dylib").write_bytes(b"fixture")
            load = struct.pack("<6I48s", 0xC, 72, 24, 0, 0, 0, b"@rpath/Shaders.dylib")
            for count in (0, 1, 2):
                header = struct.pack("<8I", 0xFEEDFACF, 0x100000C, 0, 2, count, count * len(load), 0, 0)
                (app / "Spotify").write_bytes(header + load * count)
                if count == 1:
                    clover.verify(app)
                else:
                    with self.assertRaisesRegex(ValueError, "one Clover dependency"):
                        clover.verify(app)


if __name__ == "__main__":
    unittest.main()
