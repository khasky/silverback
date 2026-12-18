from __future__ import annotations

import json
import pathlib
import re

from .instructions import CORE, ROOT

HOOKS_FILE = "hooks/plugin-hooks.json"


def plugin_hooks() -> list[dict]:
    hooks = json.loads((ROOT / HOOKS_FILE).read_text(encoding="utf-8"))
    return [dict(hook, event=event) for event, groups in hooks.get("hooks", {}).items()
            for group in groups for hook in group.get("hooks", [])]


def plugin_manifests_resolve() -> list[str]:
    # Claude Code and Codex install the repository as a plugin, Gemini CLI and
    # Qwen Code as an extension. Nothing in a session fails loudly when a manifest names a file
    # that moved - the ruleset just goes missing - so the gate is that the
    # manifests agree and that every path a hook runs still exists.
    plugin = json.loads((ROOT / ".claude-plugin" / "plugin.json").read_text(encoding="utf-8"))
    market = json.loads((ROOT / ".claude-plugin" / "marketplace.json").read_text(encoding="utf-8"))
    codex = json.loads((ROOT / ".codex-plugin" / "plugin.json").read_text(encoding="utf-8"))
    gemini = json.loads((ROOT / "gemini-extension.json").read_text(encoding="utf-8"))
    qwen = json.loads((ROOT / "qwen-extension.json").read_text(encoding="utf-8"))

    found = []
    for source, manifest in (("plugin.json", plugin), (".codex-plugin/plugin.json", codex),
                             ("gemini-extension.json", gemini), ("qwen-extension.json", qwen)):
        if manifest.get("name") != "silverback":
            found.append(f"{source} name is {manifest.get('name')!r}")
    # Both khasky repositories declare the same marketplace with the same two
    # plugins, this one from the checkout and Agent Skills by url: two
    # marketplaces of one name cannot be added side by side, so each has to
    # offer everything the other does.
    skills = {"source": "url", "url": "https://github.com/khasky/agent-skills.git"}
    if market.get("name") != "khasky":
        found.append(f"marketplace.json is named {market.get('name')!r}, expected 'khasky'")
    entries = {p.get("name"): p.get("source") for p in market.get("plugins", [])}
    if entries != {plugin.get("name"): "./", "agent-skills": skills}:
        found.append(f"marketplace.json lists {entries}, expected {plugin.get('name')!r} from './' and 'agent-skills' from {skills['url']}")
    for key in ("description", "license"):
        if not plugin.get(key):
            found.append(f"plugin.json is missing {key}")
    # version is omitted on purpose: Claude Code then tracks the commit and
    # every push reaches installed users, with no bump to forget.
    if "version" in plugin:
        found.append("plugin.json pins a version - installed users then stay on it until the next bump")
    for source, manifest in (("plugin.json", plugin), (".codex-plugin/plugin.json", codex)):
        if manifest.get("hooks") != f"./{HOOKS_FILE}":
            found.append(f"{source} points its hooks at {manifest.get('hooks')!r}, not ./{HOOKS_FILE}")
    # Gemini CLI runs hooks/hooks.json from an extension's root with its own
    # event names and without the plugin-root variables these hooks rely on.
    if (ROOT / "hooks" / "hooks.json").exists():
        found.append("hooks/hooks.json exists - Gemini CLI would run it as extension hooks")
    for source, manifest in (("gemini-extension.json", gemini), ("qwen-extension.json", qwen)):
        if manifest.get("contextFileName") != CORE:
            found.append(f"{source} loads {manifest.get('contextFileName')!r}, not {CORE}")
    # The root plugin.json is the Agent Plugins 1.0 manifest awesome-copilot
    # requires. Its schema is closed, so a field outside it fails their intake;
    # Copilot CLI then reads its hooks from the fixed Agent Plugins path, and
    # the version has to follow the release bump of the extension manifests.
    agent = json.loads((ROOT / "plugin.json").read_text(encoding="utf-8"))
    if agent.get("$schema") != "https://agent-plugins.org/schemas/1.0.0/plugin.schema.json":
        found.append(f"plugin.json $schema is {agent.get('$schema')!r}, not Agent Plugins 1.0.0")
    extra = set(agent) - {"$schema", "name", "version", "description", "author", "homepage",
                          "repository", "license", "keywords", "extensions"}
    if extra:
        found.append(f"plugin.json has fields outside Agent Plugins 1.0: {sorted(extra)}")
    if agent.get("name") != "silverback" or not agent.get("description"):
        found.append("plugin.json needs name silverback and a description")
    if qwen.get("version") != gemini.get("version"):
        found.append("Qwen and Gemini extension versions differ")
    if agent.get("version") != gemini.get("version"):
        found.append(f"plugin.json version {agent.get('version')!r} differs from gemini-extension.json "
                     f"{gemini.get('version')!r}")
    # Codex (codex-cli 0.177) takes the root manifest once it exists and reads
    # hooks only from its own extension block there: without it no hook runs.
    openai = agent.get("extensions", {}).get("com.openai", {})
    if openai.get("hooks") != codex.get("hooks") or openai.get("interface") != codex.get("interface"):
        found.append("plugin.json extensions[\"com.openai\"] hooks and interface differ from "
                     ".codex-plugin/plugin.json - Codex would load no hooks")
    # awesome-codex-plugins lists a plugin only with a semver version and an icon.
    if codex.get("version") != gemini.get("version"):
        found.append(f".codex-plugin/plugin.json version {codex.get('version')!r} differs from "
                     f"gemini-extension.json {gemini.get('version')!r}")
    icon = codex.get("interface", {}).get("composerIcon", "")
    if not icon or not (ROOT / icon).is_file():
        found.append(f".codex-plugin/plugin.json composerIcon {icon!r} is not a file in the repository")
    if not (ROOT / "com.github.copilot" / "hooks" / "hooks.json").is_file():
        found.append("com.github.copilot/hooks/hooks.json is missing - Copilot CLI would load no hooks")

    hooks = plugin_hooks()
    if not any("load-core.sh" in hook.get("command", "") for hook in hooks):
        found.append(f"no hook runs load-core.sh - an installed plugin would load no {CORE}")
    for hook in hooks:
        # Codex runs commandWindows through PowerShell, where `bash` may resolve
        # to WSL, so every hook carries a PowerShell twin of its script.
        script = re.search(r"hooks/([a-z-]+)\.sh", hook.get("command", ""))
        twin = hook.get("commandWindows", "")
        if script and f"hooks/{script.group(1)}.ps1" not in twin:
            found.append(f"{hook['event']} hook {script.group(0)} has no commandWindows running "
                         f"hooks/{script.group(1)}.ps1")
    # Trailing punctuation belongs to the sentence a hook prints, not to the
    # path: "${CLAUDE_PLUGIN_ROOT}/rules/." names rules/.
    text = " ".join(hook.get("command", "") + " " + hook.get("commandWindows", "") for hook in hooks)
    referenced = {match.rstrip("./") for match in
                  re.findall(r"\$\{(?:CLAUDE_)?PLUGIN_ROOT\}/([A-Za-z0-9._/-]+)", text)}
    for path in sorted(referenced):
        if not (ROOT / path).exists():
            found.append(f"{HOOKS_FILE} reads {path}, which is not in the repository")

    # Copilot CLI, Grok Build, Qwen Code and Kimi Code wire the same scripts from
    # their own files; a script named there that moved fails as silently.
    copilot = json.loads((ROOT / ".github" / "plugin" / "plugin.json").read_text(encoding="utf-8"))
    grok = json.loads((ROOT / ".grok-plugin" / "plugin.json").read_text(encoding="utf-8"))
    for source, manifest in ((".github/plugin/plugin.json", copilot), (".grok-plugin/plugin.json", grok)):
        if manifest.get("name") != "silverback":
            found.append(f"{source} name is {manifest.get('name')!r}")
    for source in (copilot.get("hooks", ""), grok.get("hooks", ""), "qwen-extension.json", "kimi.plugin.json"):
        if not (ROOT / source).is_file():
            found.append(f"hooks file {source!r} is missing")
            continue
        text = (ROOT / source).read_text(encoding="utf-8")
        json.loads(text)
        for path in sorted(set(re.findall(r"hooks/[a-z-]+\.(?:sh|ps1)", text))):
            if not (ROOT / path).is_file():
                found.append(f"{source} runs {path}, which is not in the repository")
    return found


GATES = [
    ("plugin and extension manifests and every hook path still resolve", plugin_manifests_resolve),
]
