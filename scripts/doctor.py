"""Check local plugin installation and hook behavior without a model request."""

from __future__ import annotations

import argparse
import collections
import json
import os
import pathlib
import shutil
import subprocess
import tempfile
import threading

from checks.runtime import FIXTURE_ENV, ROOT, find_bash

PLUGIN = "silverback@khasky"


def trust(codex, env):
    # hooks/list is read-only. Never approve a hook on the user's behalf.
    with subprocess.Popen([codex, "app-server"], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          stderr=subprocess.DEVNULL, env=env, cwd=ROOT, text=True, encoding="utf-8") as proc:
        timer = threading.Timer(20, proc.kill)
        timer.start()
        try:
            for i, method, params in [
                (1, "initialize", {"clientInfo": {"name": "silverback", "version": "1"},
                                   "capabilities": {"experimentalApi": True}}),
                (2, "hooks/list", {"cwds": [str(ROOT)]}),
            ]:
                proc.stdin.write(json.dumps(dict(id=i, method=method, params=params)) + "\n")
                proc.stdin.flush()
                for line in proc.stdout:
                    reply = json.loads(line)
                    if reply.get("id") == i:
                        break
                else:
                    raise RuntimeError("Codex hook query failed or timed out")
                if "error" in reply:
                    raise RuntimeError(f"Codex rejected {method}")
                if i == 1:
                    proc.stdin.write('{"method":"initialized"}\n')
            hooks = [hook for group in reply["result"]["data"] for hook in group["hooks"]
                     if hook.get("pluginId") == PLUGIN]
            statuses = collections.Counter(h["trustStatus"] if h["enabled"] else "disabled" for h in hooks)
            print("Codex hook status", dict(statuses))
            return hooks
        finally:
            timer.cancel()
            if proc.poll() is None:
                proc.terminate()


def check(name, installed):
    cli = shutil.which(name)
    if not cli:
        raise SystemExit(f"{name} unavailable")
    with tempfile.TemporaryDirectory() as temp:
        root = pathlib.Path(temp)
        env = dict(FIXTURE_ENV, CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC="1")
        if not installed:
            env.update(CLAUDE_CONFIG_DIR=temp, CODEX_HOME=temp)

        def run(*args):
            result = subprocess.run([cli, *args], env=env, cwd=ROOT, stdin=subprocess.DEVNULL,
                                    text=True, encoding="utf-8", capture_output=True, timeout=30)
            if result.returncode:
                raise SystemExit(f"{name} {' '.join(args)} failed ({result.returncode})")
            return result.stdout

        print(run("--version").strip())
        if not installed:
            if name == "claude":
                report = json.loads(run("plugin", "validate", ".", "--json"))
                print("Claude manifest warnings", [w["message"] for w in report["manifest"]["warnings"]])
            run("plugin", "marketplace", "add", "./")
            run("plugin", "add" if name == "codex" else "install", PLUGIN)
        listing = json.loads(run("plugin", "list", "--json"))
        entries = listing["installed"] if name == "codex" else listing
        entry = next((p for p in entries if p.get("pluginId", p.get("id")) == PLUGIN), None)
        if not entry or not entry["enabled"]:
            raise SystemExit(f"{name}: Silverback missing or disabled")
        print(name, entry["version"], "enabled")
        if name == "codex":
            hooks = trust(cli, env)
            manifest = json.loads((ROOT / "hooks/plugin-hooks.json").read_text(encoding="utf-8"))
            # Codex has no PostToolUseFailure event and skips its registration.
            expected = sum(len(group["hooks"]) for event, groups in manifest["hooks"].items()
                           if event != "PostToolUseFailure" for group in groups)
            if len(hooks) != expected:
                raise SystemExit(f"expected {expected} registrations, got {len(hooks)}")
            if installed and any(h["trustStatus"] != "trusted" or not h["enabled"] for h in hooks):
                raise SystemExit("Inspect Settings > Hooks or /hooks before relying on Silverback")
        if installed:
            return
        cache = root / "plugins/cache/khasky/silverback"
        plugin = next(p for p in cache.iterdir() if (p / "AGENTS.md").is_file())
        for source in [ROOT / "AGENTS.md", *(ROOT / "hooks").glob("*"), *(ROOT / "rules").glob("*.md")]:
            if (plugin / source.relative_to(ROOT)).read_bytes() != source.read_bytes():
                raise SystemExit(f"{name} installed different contents for {source.name}")
        # Exercise the installed scripts directly in a temporary profile. The client
        # still owns trust and dispatch, which may require interactive review.
        windows = name == "codex" and os.name == "nt"
        launcher = ["powershell", "-NoProfile", "-NonInteractive", "-File"] if windows else [find_bash()]
        sandbox = dict(env, HOME=temp, USERPROFILE=temp)
        for script, args, payload, marker in [
            ("load-core", ["1"], {}, "## Boundaries"), ("load-core", ["2"], {}, "## Commits"),
            ("guard", [], {"tool_input": {"command": "git status"}}, ""),
            ("guard-files", [], {"tool_input": {"file_path": "AGENTS.md"}}, "permissionDecision"),
        ]:
            path = plugin / "hooks" / (script + (".ps1" if windows else ".sh"))
            result = subprocess.run([*launcher, str(path), *args], cwd=ROOT, env=sandbox, input=json.dumps(payload),
                                    text=True, capture_output=True, encoding="utf-8", timeout=10, check=True)
            if marker not in result.stdout or (not marker and result.stdout.strip()):
                raise SystemExit(f"{name}: unexpected output from {script}")
        print(name, "installed files and hook probes passed")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--client", choices=("claude", "codex"))
    parser.add_argument("--installed", action="store_true", help="inspect current profile without installation")
    args = parser.parse_args()
    for client in ([args.client] if args.client else ["claude", "codex"]):
        check(client, args.installed)
