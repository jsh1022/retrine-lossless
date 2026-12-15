import struct
import tempfile
import unittest
from pathlib import Path

import clover


class CloverTests(unittest.TestCase):
    def test_host_requires_all_exports(self):
        header = "X(SGOne) X(SGTwo)"
        clover.check_host(header, {"_SGOne", "_SGTwo"})
        with self.assertRaisesRegex(ValueError, "SGTwo"):
            clover.check_host(header, {"_SGOne"})
        with self.assertRaisesRegex(ValueError, "shader library"):
            clover.check_host(header, {"_SGOne", "_SGTwo", "_SGShaderPortSections"})
        with self.assertRaisesRegex(ValueError, "required host API"):
            clover.check_host("", set())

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
