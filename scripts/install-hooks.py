#!/usr/bin/env python3
"""Installs the pre-commit gate: run `python3 scripts/install-hooks.py` once per clone.

The hook is a shell stub because that is what git executes; every check it runs
lives in scripts/lint.py, which CI runs too.
"""

from __future__ import annotations

import pathlib
import os
import stat
import tempfile
import subprocess
import sys

MARKER = "silverback pre-commit"

STUB = f"""#!/bin/sh
# {MARKER}: check the staged tree, including partially staged files.
root=$(git rev-parse --show-toplevel) || exit 1
for py in python3 python py; do
    if command -v "$py" >/dev/null 2>&1 && "$py" -c 'import sys; sys.exit(sys.version_info < (3, 10))'; then
        exec "$py" "$root/scripts/install-hooks.py" --check-index
    fi
done
echo "pre-commit: Python 3.10 or later is required" >&2
exit 1
"""

ROOT = pathlib.Path(__file__).resolve().parent.parent


def git(*args: str) -> str:
    return subprocess.run(["git", *args], cwd=ROOT, check=True,
                          capture_output=True, text=True).stdout.strip()


def check_index() -> int:
    # Use the active index, including Git's temporary index for commit --only.
    with tempfile.TemporaryDirectory() as folder:
        git("checkout-index", "--all", "--prefix=" + pathlib.Path(folder).as_posix() + "/")
        env = dict(os.environ, GIT_DIR=git("rev-parse", "--absolute-git-dir"),
                   GIT_WORK_TREE=folder, GIT_INDEX_FILE=git("rev-parse", "--path-format=absolute",
                                                            "--git-path", "index"))
        return subprocess.run([sys.executable, "scripts/lint.py"], cwd=folder, env=env).returncode


def main() -> int:
    if pathlib.Path(git("rev-parse", "--show-toplevel")).resolve() != ROOT:
        sys.exit("Run the installer from a Silverback clone")
    if sys.argv[1:] == ["--check-index"]:
        return check_index()
    if sys.argv[1:]:
        sys.exit("usage: install-hooks.py [--check-index]")
    common = pathlib.Path(git("rev-parse", "--path-format=absolute", "--git-common-dir"))
    directory = pathlib.Path(git("rev-parse", "--path-format=absolute", "--git-path", "hooks")).resolve()
    if directory != (common / "hooks").absolute() and not directory.is_relative_to(ROOT):
        sys.exit("External hooks directory in use. Chain the Silverback check from the existing hook.")
    directory.mkdir(parents=True, exist_ok=True)
    hook = directory / "pre-commit"
    if hook.is_symlink() or (hook.exists() and not hook.read_bytes().startswith(
            f"#!/bin/sh\n# {MARKER}:".encode())):
        sys.exit(f"Refusing to overwrite {hook}. Merge it manually.")
    with tempfile.NamedTemporaryFile(dir=directory, delete=False) as output:
        temp = pathlib.Path(output.name)
        output.write(STUB.encode())
    try:
        temp.chmod(temp.stat().st_mode | stat.S_IXUSR)
        os.replace(temp, hook)
    finally:
        temp.unlink(missing_ok=True)
    print(f"installed {hook}")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except subprocess.CalledProcessError as error:
        sys.exit(error.stderr or str(error))
