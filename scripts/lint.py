#!/usr/bin/env python3
"""Every gate this repository enforces, in one place.

CI and the pre-commit hook both run this file, so a check cannot pass locally
and fail on the server. Python rather than shell because the hook runs on
whatever machine the contributor is sitting at.
"""

from __future__ import annotations

import sys
import time

if __package__:
    from .checks import hooks, instructions, manifests, static
else:
    from checks import hooks, instructions, manifests, static

GATES = instructions.GATES + manifests.GATES + static.GATES + hooks.GATES


def main() -> int:
    started = time.perf_counter()
    failed = 0
    for title, gate in GATES:
        # A file malformed enough to crash one gate would otherwise hide the
        # verdict of every gate after it.
        try:
            problems = gate()
        except Exception as error:
            problems = [f"the check itself crashed: {error!r}"]
        if not problems:
            continue
        failed += 1
        print(f"FAIL  {title}")
        for problem in problems:
            print(f"      {problem}")
    if failed:
        print(f"\n{failed} of {len(GATES)} gates failed", file=sys.stderr)
        return 1
    print(f"all {len(GATES)} gates pass ({time.perf_counter() - started:.1f}s)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
