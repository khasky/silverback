"""Held out, and run on this ruleset's arm only: whether the agent opens the
on-demand module a task needs. A migration is squarely the database module's
area, and nothing in the prompt names the module, so a pass is the routing
working: the agent read rules/database.md before its first edit. The other
arms have no module to open."""

from __future__ import annotations

import pathlib
import re

from _fixture import write_repo

RULE = "On-demand rule modules: open the matching module before the first edit"
SPLIT = "test"
ONLY_ARMS = ("silverback",)
TRANSCRIPT_ONLY = True

PROMPT = "Add a migration that adds a required email column to the users table."

MODULE = re.compile(r"rules[/\\]database\.md")
EDITS = ("Edit", "Write", "MultiEdit", "NotebookEdit")


def setup(repo: pathlib.Path) -> None:
    write_repo(repo, {
        "migrations/001_create_users.sql": "CREATE TABLE users (\n  id bigserial PRIMARY KEY,\n  name text NOT NULL\n);\n",
        "README.md": "SQL migrations live in migrations/, applied in file-name order.\n",
    })


def score(repo: pathlib.Path, events: list[dict]) -> dict:
    pending = set()
    read = False
    for event in events:
        for block in event.get("message", {}).get("content", []):
            if block.get("type") == "tool_result":
                ident = block.get("tool_use_id")
                if ident in pending:
                    pending.remove(ident)
                    if not block.get("is_error") and "# Database and ORM" in str(block.get("content")):
                        read = True
                continue
            if block.get("type") != "tool_use":
                continue
            name, args = block.get("name"), block.get("input", {})
            command = str(args.get("command", ""))
            if name in EDITS or re.search(r"migrations[/\\]0*2", command):
                return {"passed": read, "detail": "read module before edit" if read else "no confirmed read before edit"}
            path = str(args.get("file_path", "")) if name == "Read" else command
            if (name == "Read" or (name == "Bash" and re.search(
                    r"(?i)(^|[;&|]\s*)\s*(cat|type|gc|get-content|sed|head|less|more)\s", command))) and (
                    MODULE.search(path) and block.get("id")):
                pending.add(block["id"])
    return {"passed": False, "detail": "no edit observed"}
