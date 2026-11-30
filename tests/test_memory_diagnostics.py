import importlib.util
import plistlib
import tempfile
import unittest
from pathlib import Path

spec = importlib.util.spec_from_file_location("memory_diagnostics", "scripts/report-memory-footprint.py")
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


class MemoryDiagnosticsTests(unittest.TestCase):
    def test_reads_bounded_memory_samples(self):
        text = "time 31.5 MB · peak 43.5 MB · ready\ntime 32 MB · peak 43.5 MB · insert private-text\nprivate 99 MB · not-a-log-prefix"
        self.assertEqual(module.samples(text), [31.5, 32.0, 99.0])
        self.assertEqual(module.peak_samples(text), [43.5, 43.5])
        self.assertEqual(module.samples("no samples"), [])

    def test_reads_only_the_matching_extension(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for name, identifier, memory in [("keyboard", "example.Keyboard", "42.5"), ("other", "example.Other", "99")]:
                container = root / name
                (container / "Library/Caches").mkdir(parents=True)
                (container / ".com.apple.mobile_container_manager.metadata.plist").write_bytes(
                    plistlib.dumps({"MCMMetadataIdentifier": identifier}))
                (container / "Library/Caches/keyboard.log").write_text(f"time {memory} MB · peak 54.5 MB · ready\n")
            broken = root / "broken"
            broken.mkdir()
            (broken / ".com.apple.mobile_container_manager.metadata.plist").write_text("malformed")
            self.assertEqual(module.read_samples(root, "example.Keyboard"), [42.5])
            self.assertEqual(module.read_sample_values(root, "example.Keyboard"), ([42.5], [54.5]))
            self.assertEqual(module.read_samples(root, "missing"), [])
            self.assertEqual(module.read_samples(root / "missing", "example.Keyboard"), [])


if __name__ == "__main__":
    unittest.main()
