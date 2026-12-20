"""Native hook fixtures, isolated from the developer's profile and Git index."""
from __future__ import annotations

import atexit
import json
import os
import pathlib
import shutil
import subprocess
import threading
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[2]
CORE = "AGENTS.md"


def find_bash() -> str | None:
    # On Windows the first bash on PATH can be WSL's launcher in System32,
    # which runs Linux paths; the hooks need the bash that ships with git.
    bash = shutil.which("bash")
    if bash and not any(x in bash.lower() for x in ("system32", "windowsapps")):
        return bash
    git = shutil.which("git")
    if git:
        for candidate in (pathlib.Path(git).parent.parent / "bin" / "bash.exe",
                          pathlib.Path(git).parent.parent / "usr" / "bin" / "bash.exe"):
            if candidate.is_file():
                return str(candidate)
    return None


def hook_runtimes() -> tuple[list[tuple[str, list[str], str]], list[str]]:
    # Each runtime is (name, launcher, script suffix). Both script families are
    # shipped, so a runtime that cannot be found is a gap, never a pass.
    runtimes, missing = [], []
    bash = find_bash()
    if bash:
        runtimes.append(("bash", [bash], ".sh"))
    else:
        missing.append("bash not found - the .sh hooks cannot be exercised here")
    shells = [shell for shell in (shutil.which("pwsh"), shutil.which("powershell")) if shell]
    for shell in dict.fromkeys(shells):
        runtimes.append((pathlib.Path(shell).stem.lower(),
                         [shell, "-NoProfile", "-ExecutionPolicy", "Bypass", "-File"], ".ps1"))
    if not shells:
        missing.append("PowerShell not found - the .ps1 hooks cannot be exercised here")
    return runtimes, missing


def plugin_copy(scratch: str) -> pathlib.Path:
    # Hooks run from wherever an agent unpacked the plugin, and a user profile
    # path with a space in it is common on Windows.
    root = pathlib.Path(scratch) / "plugin root with spaces"
    shutil.copytree(ROOT / "hooks", root / "hooks")
    shutil.copy2(ROOT / CORE, root / CORE)
    return root


# The pre-commit hook runs with GIT_INDEX_FILE and GIT_DIR pointing at this
# repository's commit in progress. A fixture repository's git calls would
# otherwise inherit them and write the fixture's files into that commit.
# The plugin options a hook reads stay out too, as the user's switch file does.
_git_keys = set(subprocess.run(["git", "rev-parse", "--local-env-vars"], check=True,
                               capture_output=True, text=True).stdout.split())
FIXTURE_ENV = {k: v for k, v in os.environ.items() if k not in _git_keys
               and k not in ("CLAUDE_CODE_REMOTE", "CLAUDE_PROJECT_DIR")
               and not k.startswith(("CLAUDE_PLUGIN_OPTION_", "SILVERBACK_"))}


def scratch_home(path: pathlib.Path) -> dict[str, str]:
    # The guard reads its switch file under the user's home, so a run against
    # the real one would test whatever the user last switched off.
    path.mkdir(parents=True, exist_ok=True)
    return {"HOME": str(path), "USERPROFILE": str(path)}


def run_hook(runtime: tuple[str, list[str], str], root: pathlib.Path, name: str,
             args: list[str], payload: str = "", env: dict[str, str] | None = None,
             cwd: pathlib.Path | None = None) -> subprocess.CompletedProcess:
    _, launcher, suffix = runtime
    # Keep a cold process check for each entry point, including its real stdin and exit code.
    key = (launcher[0], name)
    if key in _started and cwd is None:
        if launcher[0] not in _workers:
            _workers[launcher[0]] = Worker(launcher, suffix)
        result = _workers[launcher[0]].run(root, name, args, payload, env or {}, cwd)
    else:
        _started.add(key)
        result = subprocess.run([*launcher, str(root / "hooks" / f"{name}{suffix}"), *args],
                                input=payload, capture_output=True, text=True, encoding="utf-8",
                                env={**FIXTURE_ENV, **(env or {})}, cwd=cwd, timeout=60)
    if result.returncode not in (0, 2):
        raise RuntimeError(f"{runtime[0]} {name} exited {result.returncode}: {result.stderr[:200]}")
    return result


_started = set()
_workers = {}


class Worker:
    """Reuse native interpreters. Run each hook in a script scope or subshell."""

    def __init__(self, launcher, suffix):
        self.suffix = suffix
        self.scratch = tempfile.TemporaryDirectory()
        self.directory = pathlib.Path(self.scratch.name)
        self.process = subprocess.Popen([*launcher, str(pathlib.Path(__file__).with_name("worker" + suffix))],
                                        env=FIXTURE_ENV, cwd=self.directory, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                        text=True, encoding="utf-8")
        self.process.stdin.reconfigure(newline="\n")
        atexit.register(self.close)

    def close(self):
        self.process.stdin.close()
        try:
            self.process.wait(timeout=3)
        except subprocess.TimeoutExpired:
            self.process.kill()
            self.process.wait()
        self.process.stdout.close()
        self.scratch.cleanup()

    def run(self, root, name, args, payload, env, cwd):
        path = str(root / "hooks" / (name + self.suffix))
        request = dict(path=path, arguments=args, payload=payload, env=env, cwd=str(cwd or ROOT))
        timer = threading.Timer(60, self.process.kill)
        timer.start()
        try:
            if self.suffix == ".sh":
                (self.directory / "input").write_bytes(payload.encode())
                # NUL-free fixture arguments only. The payload always travels as data.
                fields = [pathlib.Path(path).as_posix(), *args, "",
                          *(f"{k}={pathlib.Path(v).as_posix() if k in ('HOME', 'USERPROFILE') else v}"
                            for k, v in env.items())]
                if any("\n" in v or "\r" in v for v in fields):
                    raise ValueError("multiline fixture argument")
                self.process.stdin.write(str(len(fields)) + "\n" + "\n".join(fields) + "\n")
            else:
                self.process.stdin.write(json.dumps(request) + "\n")
            self.process.stdin.flush()
            line = self.process.stdout.readline()
            if not line:
                raise RuntimeError(f"{path}: worker exited or timed out")
            if self.suffix == ".sh":
                return subprocess.CompletedProcess([path, *args], int(line),
                    (self.directory / "output").read_text(encoding="utf-8"),
                    (self.directory / "error").read_text(encoding="utf-8"))
            response = json.loads(line)
        finally:
            timer.cancel()
        return subprocess.CompletedProcess([path, *args], response["code"], response["out"], response["err"])
