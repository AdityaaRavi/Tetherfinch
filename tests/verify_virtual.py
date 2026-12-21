"""Compare host and AVFoundation viewer statistics without retaining video."""

import re
import sys
from pathlib import Path

# OBS Studio 32.2.2 placeholder sampled by levels() at 1920 x 1080.
IDLE = (0, 43, 255)


def samples(log):
    return [tuple(map(int, row)) for row in re.findall(r"min/avg/max (\d+)/(\d+)/(\d+)", log)]


def verify(host, client):
    if "Source client released, camera idle" not in host:
        raise ValueError("Host did not return to idle")
    if "width: 1920, height: 1080" not in client:
        raise ValueError("Viewer did not receive 1080p")

    sent = samples(host)
    received = samples(client)
    if len(sent) < 5 or len(received) < 12:
        raise ValueError("Insufficient host or viewer samples")

    # Allow startup latency. After the first matching frame, a sampled
    # placeholder indicates a possible dropout even if later frames recover.
    matched = 0
    for index, sample in enumerate(received):
        if sample == IDLE:
            if matched:
                raise ValueError(f"OBS idle graphic returned at sample {index}")
            continue
        low, mean, high = sample
        if high - low > 5 and any(abs(mean - s[1]) <= 2 for s in sent):
            matched += 1
    if matched < 10:
        raise ValueError(f"Only {matched} samples matched the host")
    return matched


if __name__ == "__main__":
    root = Path(sys.argv[1])
    count = verify((root / "host").read_text(), (root / "client").read_text())
    print(f"Independent 1080p reader matched {count} samples. Automatic start and explicit stop passed.")
