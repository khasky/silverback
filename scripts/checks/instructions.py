from __future__ import annotations

import json
import pathlib
import re
import subprocess
from functools import lru_cache

ROOT = pathlib.Path(__file__).resolve().parents[2]
CORE = "AGENTS.md"
CORE_LINE_LIMIT = 200
CORE_BYTE_LIMIT = 32 * 1024
INDEX_HEADING = "## On-demand rule modules"
# The module index lives in its own file, read when a task leaves the core:
# kept out of the always-loaded core, it costs nothing on a turn that needs
# no module.
INDEX_FILE = "rules/INDEX.md"


@lru_cache(maxsize=None)
def read(path: str) -> str:
    return (ROOT / path).read_text(encoding="utf-8")


@lru_cache(maxsize=1)
def sources() -> list[str]:
    out = subprocess.run(["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard"],
                         cwd=ROOT, capture_output=True, check=True)
    return sorted({p for p in out.stdout.decode("utf-8").split("\0") if p and (ROOT / p).is_file()})


def tracked_markdown() -> list[str]:
    return [p for p in sources() if p.endswith(".md")]


def modules() -> list[str]:
    return sorted(p.relative_to(ROOT).as_posix() for p in (ROOT / "rules").glob("*.md")
                  if p.relative_to(ROOT).as_posix() != INDEX_FILE)


def strip_comments(line: str) -> str:
    return re.sub(r"<!--.*-->", "", line)


def core_under_line_limit() -> list[str]:
    # The cap is an instruction budget: models follow roughly 150-200
    # instructions reliably, and the module index below the heading is a lookup
    # table, one clause per module, not an instruction. A core that lost the
    # heading has no index, so the whole file counts.
    sections = read(CORE).split(f"\n{INDEX_HEADING}", 1)
    lines = sections[0].rstrip("\n").count("\n") + 1
    if lines <= CORE_LINE_LIMIT:
        return []
    return [f"{CORE}: {lines} instruction lines above the module index, "
            f"{lines - CORE_LINE_LIMIT} over the {CORE_LINE_LIMIT}-line cap"]


def core_under_byte_limit() -> list[str]:
    # Codex reads project instructions up to its default project_doc_max_bytes
    # and truncates the rest without a warning, index included. A Windows
    # checkout with CRLF line endings is the largest form the file takes, so
    # that is the size counted, whatever this checkout uses.
    text = (ROOT / CORE).read_bytes().replace(b"\r\n", b"\n")
    size = len(text) + text.count(b"\n")
    if size <= CORE_BYTE_LIMIT:
        return []
    return [f"{CORE}: {size} bytes, {size - CORE_BYTE_LIMIT} over the "
            f"{CORE_BYTE_LIMIT}-byte cap"]


def markdown_has_no_ellipsis_glyph() -> list[str]:
    return [f"{source}:{number}: ellipsis glyph, write three plain dots"
            for source in tracked_markdown()
            for number, line in enumerate(read(source).splitlines(), 1)
            if "…" in line]


# Everything from the module index down is trigger text - that is where tool
# names belong. gitleaks and commitlint are absent from the list on purpose:
# both appear inside an explicit presence check, which CONTRIBUTING allows.
CORE_TOOLS = (r"ripgrep|rg --no-ignore|npm|pnpm|yarn|npx|vitest|jest|playwright|prisma|"
              r"drizzle|zod|eslint|prettier|biome|webpack|django|rails|pytest|ponytail")


def core_names_no_tool() -> list[str]:
    core = re.split(rf"^{re.escape(INDEX_HEADING)}", read(CORE), flags=re.M)[0]
    found = []
    for number, line in enumerate(core.splitlines(), 1):
        for hit in re.findall(rf"\b({CORE_TOOLS})\b", strip_comments(line), re.I):
            found.append(f"{CORE}:{number}: {hit} is named outside a presence check")
    return found


# CONTRIBUTING's stack-agnostic tests, mechanized over every module, trigger
# lines included: no module is gated on a stack. A blocklisted name passes only
# on a line marked as an example (e.g. / or equivalent), or on a line that
# names two or more ecosystems side by side, which gives the advice across
# ecosystems. Curated like the core blocklist: a name that belongs elsewhere
# joins the exception filters here, never waved through.
ECOSYSTEMS = {
    "js": r"TypeScript|Node\.js|npm|pnpm|yarn|npx",
    "python": r"Python|pip|PyPI|uvx|pipx",
    "jvm": r"JVM|Java|Kotlin|Maven|Gradle",
    "ruby": r"Ruby|RubyGems",
    "php": r"PHP|Composer",
    "rust": r"Rust|Cargo",
    "go": r"Go modules",
    "dotnet": r"\.NET|NuGet",
}
STACK_NAMES = (r"Next\.js|Nuxt|React|Vue|Angular|Svelte|Zustand|Pinia|TanStack|SWR|Redis|"
               r"Prisma|Drizzle|husky|lint-staged|Turborepo|Kubernetes|Dockerfile|Docker|"
               r"Terraform|Pulumi|Vitest|Jest|Playwright|Express|Fastify|Stripe|"
               r"GitHub Actions|PostgreSQL|Postgres|SQLite|MySQL|JSX|"
               r"TypeScript|Node\.js|npm|pnpm|yarn|npx|Python|JVM|Java|Kotlin|Ruby|PHP|Rust|\.NET")
STACK_EXAMPLE_MARKERS = re.compile(r"e\.g\.|equivalent")


def names_several_ecosystems(line: str) -> bool:
    return sum(1 for names in ECOSYSTEMS.values()
               if re.search(rf"(?<![\w.])({names})\b", line)) >= 2


def module_descriptions() -> list[tuple[str, int, str]]:
    # Every place a module is described: its own file, its entry in the index
    # file and in the core's pointer to it, and its entry in llms.txt. The core
    # above the index heading has its own gate, so it is not scanned here.
    lines = [(path, number, raw) for path in modules()
             for number, raw in enumerate(read(path).splitlines(), 1)]
    core = read(CORE).splitlines()
    index_start = next((i for i, line in enumerate(core) if line.startswith(INDEX_HEADING)),
                       len(core))
    lines += [(CORE, number, raw)
              for number, raw in enumerate(core[index_start:], index_start + 1)]
    lines += [(INDEX_FILE, number, raw)
              for number, raw in enumerate(read(INDEX_FILE).splitlines(), 1)]
    lines += [("llms.txt", number, raw)
              for number, raw in enumerate(read("llms.txt").splitlines(), 1)]
    return lines


def modules_name_no_stack() -> list[str]:
    found = []
    for path, number, raw in module_descriptions():
        line = strip_comments(raw)
        if STACK_EXAMPLE_MARKERS.search(line) or names_several_ecosystems(line):
            continue
        for hit in re.findall(rf"\b({STACK_NAMES})\b", line):
            found.append(f"{path}:{number}: {hit} is named outside a marked example "
                         "or a cross-ecosystem line")
    return found


def modules_listed_in_index() -> list[str]:
    # A module missing from the index is never opened, since the agent picks
    # modules from it; a core that no longer points at the index hides all of
    # them at once.
    sections = read(CORE).split(INDEX_HEADING, 1)
    found = [] if len(sections) == 2 and INDEX_FILE in sections[1] else [
        f"{CORE} has no {INDEX_HEADING!r} section pointing at {INDEX_FILE}"]
    index = read(INDEX_FILE)
    return found + [f"orphan: {path} is not in {INDEX_FILE}" for path in modules()
                    if path not in index]


# A module is paid for in full each time a task opens it, so its budget counts
# words: a line budget lets a module grow by lengthening its lines.
MODULE_WORD_LIMIT = 3500


def modules_under_word_limit() -> list[str]:
    found = []
    for path in modules():
        words = len(read(path).split())
        if words > MODULE_WORD_LIMIT:
            found.append(f"{path}: {words} words, over the {MODULE_WORD_LIMIT}-word module cap - "
                         f"split it along a trigger a task can see")
    return found


FRONTMATTER = re.compile(r"\A---\n(.*?)\n---\n\n", re.DOTALL)


def modules_open_with_trigger() -> list[str]:
    return [f"{path}: missing 'Read this when' trigger line in the first 5 lines after the frontmatter"
            for path in modules()
            if not any(line.startswith("Read this when ")
                       for line in FRONTMATTER.sub("", read(path).replace("\r\n", "\n")).splitlines()[:5])]


def modules_carry_frontmatter_matching_the_index() -> list[str]:
    # The frontmatter is what a rules engine (trigger: model_decision) routes
    # on; the index line is what an agent reading
    # rules/INDEX.md routes on. Two texts for one trigger drift, so they match.
    index = dict(re.findall(r"^- `(rules/[a-z0-9-]+\.md)`: (.+)$", read(INDEX_FILE), re.M))
    found = []
    for path in modules():
        match = FRONTMATTER.match(read(path).replace("\r\n", "\n"))
        if not match:
            found.append(f"{path}: no frontmatter (description, trigger: model_decision)")
            continue
        fields = dict(line.split(": ", 1) for line in match.group(1).splitlines() if ": " in line)
        if fields.get("trigger") != "model_decision":
            found.append(f"{path}: frontmatter trigger is {fields.get('trigger')!r}, not model_decision")
        try:
            description = json.loads(fields.get("description", "null"))
        except ValueError:
            description = None
        entry = index.get(path)
        if not description or not entry or description != entry[0].upper() + entry[1:]:
            found.append(f"{path}: frontmatter description {description!r} differs from its "
                         f"{INDEX_FILE} line {entry!r}")
    return found


def llms_in_sync() -> list[str]:
    llms = read("llms.txt")
    found = [f"missing from llms.txt: {path}" for path in modules() if path not in llms]
    for path in sorted(set(re.findall(r"rules/[a-z0-9-]+\.md", llms))):
        if not (ROOT / path).is_file():
            found.append(f"stale llms.txt entry: {path}")
    return found


def llms_links_exist() -> list[str]:
    # llms.txt uses absolute URLs by spec, so the relative-link gate never sees
    # it; map each blob URL back to a repository path instead.
    return [f"llms.txt links to a missing file: {path}"
            for path in sorted(set(re.findall(r"blob/main/([^)]+)", read("llms.txt"))))
            if not (ROOT / path).is_file()]


def referenced_modules_exist() -> list[str]:
    referenced = set()
    for source in tracked_markdown():
        referenced.update(re.findall(r"rules/[a-z0-9-]+\.md", read(source)))
    return [f"dangling reference: {path}" for path in sorted(referenced)
            if not (ROOT / path).is_file()]


def relative_links_resolve() -> list[str]:
    found = []
    for source in tracked_markdown():
        directory = (ROOT / source).parent
        for target in re.findall(r"\]\(([^)]+)\)", read(source)):
            target = target.split("#", 1)[0]
            if not target or target.startswith(("http", "mailto:")):
                continue
            if not (directory / target).exists():
                found.append(f"{source}: broken link -> {target}")
    return found


def code_fences_balanced() -> list[str]:
    found = []
    for source in tracked_markdown():
        fences = sum(1 for line in read(source).splitlines() if line.startswith("```"))
        if fences % 2:
            found.append(f"{source}: unbalanced code fences ({fences})")
    return found


# The ruleset obeys the rule it publishes. The blocklist is read out of
# rules/markdown.md rather than copied here, so adding a phrase there extends
# this gate in the same edit and no second list can drift. markdown.md itself
# is skipped: there the phrases are the list.
#
# Conditional entries a literal search cannot decide: the bans that hold only
# for the figurative sense, and "complete", which markdown.md names as the
# recommended replacement. They stay review checks. Curated like the blocklists
# above: a phrase joins this set only when a search genuinely cannot rule on
# it, never to wave a hit through.
CONDITIONAL = {"navigate", "landscape", "realm", "leverage", "complete"}


def prose_obeys_markdown_rules() -> list[str]:
    source = read("rules/markdown.md")
    block = source.split("Avoid these patterns unless the document's house style requires them:")[1]
    phrases = []
    for line in block.splitlines():
        # The blocklist ends at the first prose line after it - the carve-out
        # block below it is bullets too, and its quoted text names phrases
        # rather than banning them.
        if not line.startswith("- "):
            if line.strip():
                break
            continue
        phrases += [p for p in re.findall(r'"([^"]+)"', line)
                    if p.lower() not in CONDITIONAL and "X but also Y" not in p]
    if not phrases:
        return ["no phrases parsed out of rules/markdown.md - the list moved or changed shape"]

    # markdown.md exempts quoted examples and cited text, so the gate reads
    # prose only: source-citation comments, fences, inline code and quoted
    # spans are where a banned phrase is named rather than used.
    def prose(text: str) -> str:
        text = re.sub(r"<!--.*?-->", " ", text, flags=re.S)
        text = re.sub(r"```.*?```", " ", text, flags=re.S)
        text = re.sub(r"`[^`\n]*`", " ", text)
        return re.sub(r"\"[^\"\n]*\"", " ", text)

    found = []
    for path in tracked_markdown():
        if path == "rules/markdown.md":
            continue
        for number, line in enumerate(prose(read(path)).splitlines(), 1):
            for phrase in phrases:
                if re.search(rf"(?<!\w){re.escape(phrase)}", line, re.I):
                    found.append(f"{path}:{number}: {phrase!r} is on this repo's own blocklist")
            if re.search(r"not only\b.{0,80}?\bbut also\b", line, re.I):
                found.append(f"{path}:{number}: 'not only X but also Y' is on this repo's own blocklist")
    return found


# Characters no reader sees: zero-width, bidi controls and the Unicode Tags
# block, which can carry a whole instruction an agent reads and a reviewer
# does not (the "rules file backdoor").
HIDDEN = re.compile("[\u200b-\u200f\u202a-\u202e\u2060-\u2064\u2066-\u2069\ufeff\U000e0000-\U000e007f]")


def text_has_no_hidden_characters() -> list[str]:
    found = []
    for path in sources():
        if path.endswith(".jpg"):
            continue
        for number, line in enumerate(read(path).splitlines(), 1):
            for match in HIDDEN.finditer(line):
                found.append(f"{path}:{number}: hidden character U+{ord(match.group()):04X}")
    return found


GATES = [
    (f"core {CORE} stays under {CORE_LINE_LIMIT} instruction lines", core_under_line_limit),
    (f"core {CORE} stays under {CORE_BYTE_LIMIT} bytes", core_under_byte_limit),
    ("Markdown carries no ellipsis glyph", markdown_has_no_ellipsis_glyph),
    (f"core {CORE} names no framework, library, or non-baseline CLI", core_names_no_tool),
    ("modules name stacks only as marked examples or across ecosystems",
     modules_name_no_stack),
    (f"every rules module is listed in {INDEX_FILE}, and {CORE} points at it", modules_listed_in_index),
    ("every rules module opens with its trigger line", modules_open_with_trigger),
    ("every rules module carries frontmatter matching its index line",
     modules_carry_frontmatter_matching_the_index),
    (f"every rules module stays under {MODULE_WORD_LIMIT} words", modules_under_word_limit),
    ("llms.txt stays in sync with rules/", llms_in_sync),
    ("llms.txt links point at files that exist", llms_links_exist),
    ("every referenced rules module exists", referenced_modules_exist),
    ("relative links resolve", relative_links_resolve),
    ("code fences are balanced", code_fences_balanced),
    ("the repo's own prose obeys rules/markdown.md", prose_obeys_markdown_rules),
    ("tracked text carries no hidden Unicode characters", text_has_no_hidden_characters),
]
