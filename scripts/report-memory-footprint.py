"""Report bounded physical-memory samples from the simulator extension log."""

import plistlib
import re
import sys
from pathlib import Path

SAMPLE = re.compile(r"(?:^|\s)([0-9]+(?:\.[0-9]+)?) MB · ")


def samples(text):
    return [float(match.group(1)) for line in text.splitlines() if (match := SAMPLE.search(line))]


def read_samples(containers, bundle_id):
    result = []
    for metadata in sorted(containers.glob("*/.com.apple.mobile_container_manager.metadata.plist")):
        try:
            info = plistlib.loads(metadata.read_bytes())
            if isinstance(info, dict) and info.get("MCMMetadataIdentifier") == bundle_id:
                log = metadata.parent / "Library/Caches/keyboard.log"
                result.extend(samples(log.read_text(errors="replace")[-65_536:]))
        except (OSError, ValueError, plistlib.InvalidFileException):
            continue
    return result


def main():
    try:
        info = plistlib.loads(Path(sys.argv[2]).read_bytes())
        bundle_id = info["CFBundleIdentifier"]
        containers = Path.home() / "Library/Developer/CoreSimulator/Devices" / sys.argv[1] / "data/Containers/Data/PluginKitPlugin"
        values = read_samples(containers, bundle_id)
        limit = float(sys.argv[3]) if len(sys.argv) > 3 else None
    except (OSError, ValueError, KeyError, TypeError, IndexError, plistlib.InvalidFileException):
        values = []
        limit = None
    if values:
        print(f"MEMORY_FOOTPRINT samples={len(values)} last={values[-1]:.1f}MB peak={max(values):.1f}MB")
    else:
        print("MEMORY_FOOTPRINT samples unavailable")
    if limit is not None:
        print(f"MEMORY_FOOTPRINT_LIMIT {limit:.1f}MB")
        if not values or max(values) > limit:
            return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
