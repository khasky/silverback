"""Offline checks for source files and the staged-tree installer."""
from __future__ import annotations

import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET

from .instructions import ROOT, read, sources
from .runtime import FIXTURE_ENV, hook_runtimes


def unique_keys(items):
    result = {}
    for key, value in items:
        if key in result:
            raise ValueError(f"duplicate JSON key {key}")
        result[key] = value
    return result


def source_files() -> list[str]:
    found = []
    shells, _ = hook_runtimes()
    ps = []
    for path in sources():
        try:
            if path.endswith(".jpg"):
                raw = (ROOT / path).read_bytes()
                if not raw.startswith(b"\xff\xd8") or not raw.endswith(b"\xff\xd9"):
                    found.append(f"{path}: invalid JPEG boundaries")
                continue
            text = read(path)
            if "\0" in text:
                found.append(f"{path}: unexpected binary content")
            if path.endswith(".py"):
                compile(text, path, "exec")
            elif path.endswith(".json"):
                json.loads(text, object_pairs_hook=unique_keys)
            elif path.endswith(".svg"):
                ET.fromstring(text)
            elif path.endswith(".sh"):
                for _, launcher, suffix in shells:
                    if suffix == ".sh":
                        run = subprocess.run([*launcher, "-n", path], cwd=ROOT, env=FIXTURE_ENV,
                                             capture_output=True, text=True, timeout=10)
                        if run.returncode:
                            found.append(f"{path}: {run.stderr}")
            elif path.endswith(".ps1"):
                ps.append(path)
            elif path == "hooks/policy.txt":
                keys = []
                for line in text.splitlines():
                    key, pattern = line.split("=", 1)
                    if not pattern or key in keys:
                        found.append(f"{path}: empty or duplicate policy {key}")
                    keys.append(key)
                if set(keys) != {"agents", "memory", "git", "own", "secret", "template", "check", "search"}:
                    found.append(f"{path}: unexpected policy keys {keys}")
            elif path.endswith((".yml", ".yaml")):
                # These workflows use Bash and literal run blocks.
                for block in re.finditer(r"(?m)^([ ]*)run: (.*)(?:\n((?:\1  .*\n)*))", text):
                    command = block[3] if block[2] == "|" else block[2]
                    command = re.sub(r"\$\{\{.*?\}\}", "value", command)
                    for _, launcher, suffix in shells:
                        if suffix == ".sh":
                            run = subprocess.run([*launcher, "-n"], input=command, cwd=ROOT, env=FIXTURE_ENV,
                                                 capture_output=True, text=True, timeout=10)
                            if run.returncode:
                                found.append(f"{path}: {run.stderr}")
                for script in re.findall(r"(?m)^\s*run: .*? ((?:scripts|evals)/[\w./-]+\.py)", text):
                    if script not in sources():
                        found.append(f"{path}: missing workflow script {script}")
        except (ValueError, SyntaxError, ET.ParseError) as error:
            found.append(f"{path}: {error}")
    parser = """
    $ErrorActionPreference = 'Stop'
    foreach ($file in (ConvertFrom-Json -InputObject ([Console]::In.ReadToEnd()))) {
      $errors = $null
      $null = [Management.Automation.Language.Parser]::ParseFile(
        (Join-Path $PWD $file), [ref]$null, [ref]$errors)
      foreach ($problem in $errors) { [Console]::WriteLine("$file $problem") }
    }
    """
    for name, launcher, suffix in shells:
        if suffix == ".ps1":
            run = subprocess.run([launcher[0], "-NoProfile", "-NonInteractive", "-Command", parser],
                                 input=json.dumps(ps), text=True, capture_output=True,
                                 env=FIXTURE_ENV, cwd=ROOT, timeout=15)
            if run.returncode or run.stdout.strip():
                found.append(f"{name}: {run.stdout} {run.stderr}")
    return found


def installer() -> list[str]:
    with tempfile.TemporaryDirectory() as tmp:
        root = pathlib.Path(tmp).resolve()
        scripts = root / "scripts"
        scripts.mkdir()
        shutil.copy2(ROOT / "scripts/install-hooks.py", scripts)

        def run(*args):
            return subprocess.run(args, cwd=root, env={**FIXTURE_ENV, "GIT_CONFIG_NOSYSTEM": "1",
                                  "GIT_CONFIG_GLOBAL": os.devnull}, capture_output=True, text=True, timeout=15)

        command = [sys.executable, "scripts/install-hooks.py"]
        if run(*command).returncode == 0 or (root / "hooks/pre-commit").exists():
            return ["installer accepted a non-repository"]
        run("git", "init", "-q").check_returncode()
        hook = root / ".git/hooks/pre-commit"
        hook.parent.mkdir(exist_ok=True)
        hook.write_text("# foreign hook\n", encoding="utf-8")
        if run(*command).returncode == 0 or hook.read_text(encoding="utf-8") != "# foreign hook\n":
            return ["installer changed an unrelated hook"]
        hook.unlink()
        for _ in range(2):
            run(*command).check_returncode()
        probe = scripts / "lint.py"
        probe.write_text("raise SystemExit(17)\n", encoding="utf-8")
        run("git", "add", "scripts").check_returncode()
        probe.write_text("raise SystemExit(0)\n", encoding="utf-8")
        result = run(*command, "--check-index")
        if result.returncode != 17:
            return [f"staged lint exited {result.returncode}, expected 17: {result.stderr}"]
    return []


GATES = [
    ("source syntax, manifests and asset structure", source_files),
    ("installer preserves foreign hooks and validates the index", installer),
]
