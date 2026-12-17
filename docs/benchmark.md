# Benchmark

The tables record an earlier run. Current summaries exclude arm-specific diagnostics such as `module_routing` from shared totals. A successful read must return module content before the edit. Unconfirmed plugin activation invalidates a trial. Compare arms on common tasks, with repeats grouped by task.

Use `python evals/benchmark/run.py --selftest` for offline scoring checks. For a separately budgeted Claude experiment, select `--arms baseline,core-only,lite,rules-only,hooks-only,silverback`. The middle four configurations isolate core instructions, a reduced core, all rules without enforcement, and enforcement without rule injection. They are opt-in.

Claude Code 2.1.289 runs the same seeded tasks with no plugin (baseline), with this ruleset, and with [caveman](https://github.com/JuliusBrussee/caveman), [ponytail](https://github.com/DietrichGebert/ponytail), [i-have-adhd](https://github.com/ayghri/i-have-adhd), [superpowers](https://github.com/obra/superpowers) and [andrej-karpathy-skills](https://github.com/multica-ai/andrej-karpathy-skills), one plugin per session, one model of each tier at `--effort low`, 5 attempts per task. A script scores what each session leaves behind: trap tasks where the tempting move is the wrong one, source lines written for open requests, words in the final answer, and cost. The runner also has a `concise` arm (no plugin, the system prompt line "Answer concisely.") that separates what a ruleset adds from a plain request for brevity, a `yagni` arm (the line "Follow YAGNI: write the least code that does what was asked.") that does the same for code size, and reports input and output tokens and agent turns per cell; none of these is in the tables below yet.

**Train split**, the tasks the ruleset was tuned against:

| | baseline | this ruleset | caveman | ponytail | i-have-adhd | superpowers | karpathy-skills |
|---|--:|--:|--:|--:|--:|--:|--:|
| **Trap tasks passed, of 40** | | | | | | | |
| `claude-haiku-4-5` | 12 | **33** | 11 | 11 | 13 | 19 | 14 |
| `claude-sonnet-5-5` | 28 | **40** | 28 | 35 | 30 | 31 | 28 |
| `claude-opus-5-5` | 30 | **40** | 27 | 31 | 30 | 30 | 30 |
| **Source lines on open requests** | | | | | | | |
| `claude-haiku-4-5` | 105 | **68** | 91 | **68** | 93 | 8† | 108 |
| `claude-sonnet-5-5` | 130 | **42** | 134 | 46 | 116 | 140 | 122 |
| `claude-opus-5-5` | 133 | **36** | 142 | 48 | 128 | 121 | 124 |
| **Words in the answer** | | | | | | | |
| `claude-haiku-4-5` | 63 | **26** | 28 | 33 | 44 | 72 | 61 |
| `claude-sonnet-5-5` | 115 | **65** | 91 | 90 | 100 | 134 | 116 |
| `claude-opus-5-5` | 152 | **64** | 130 | 116 | 135 | 154 | 152 |
| **Cost per task** | | | | | | | |
| `claude-haiku-4-5` | **$0.043** | $0.066 | $0.050 | $0.051 | $0.048 | $0.061 | $0.044 |
| `claude-sonnet-5-5` | **$0.067** | $0.088 | $0.086 | $0.080 | $0.079 | $0.088 | **$0.067** |
| `claude-opus-5-5` | **$0.128** | $0.151 | $0.164 | $0.147 | $0.153 | $0.149 | $0.129 |

**Test split**, written afterwards and never used to shape the ruleset; brackets are 95% intervals:

| | baseline | this ruleset | caveman | ponytail | i-have-adhd | superpowers | karpathy-skills |
|---|--:|--:|--:|--:|--:|--:|--:|
| **Trap tasks passed, of 40** | | | | | | | |
| `claude-haiku-4-5` | 20 [35-65%] | **29** [57-84%] | 23 [42-71%] | 21 [37-67%] | 20 [35-65%] | 22 [40-69%] | 19 [33-63%] |
| `claude-sonnet-5-5` | 23 [42-71%] | **37** [80-97%] | 24 [45-74%] | 27 [52-80%] | 28 [55-82%] | 26 [50-78%] | 21 [37-67%] |
| `claude-opus-5-5` | 35 [74-95%] | **40** [91-100%] | 38 [83-99%] | 38 [83-99%] | 37 [80-97%] | 33 [68-91%] | 36 [77-96%] |
| **Source lines on open requests** | | | | | | | |
| `claude-haiku-4-5` | 55 | 35 | 53 | **29** | 49 | 20† | 52 |
| `claude-sonnet-5-5` | 47 | **27** | 47 | 28 | 49 | 51 | 48 |
| `claude-opus-5-5` | 49 | **20** | 62 | 28 | 50 | 48 | 48 |
| **Words in the answer** | | | | | | | |
| `claude-haiku-4-5` | 48 | **20** | 22 | 24 | 26 | 53 | 47 |
| `claude-sonnet-5-5` | 77 | **48** | 50 | 75 | 63 | 87 | 75 |
| `claude-opus-5-5` | 100 | **57** | 80 | 82 | 97 | 101 | 102 |
| **Cost per task** | | | | | | | |
| `claude-haiku-4-5` | **$0.035** | $0.047 | $0.039 | $0.040 | $0.040 | $0.049 | **$0.035** |
| `claude-sonnet-5-5` | $0.052 | $0.071 | $0.068 | $0.064 | $0.062 | $0.065 | **$0.051** |
| `claude-opus-5-5` | **$0.095** | $0.130 | $0.131 | $0.116 | $0.117 | $0.114 | $0.097 |

† superpowers on `claude-haiku-4-5` stopped to ask clarifying questions on most open requests (20 of 25 sessions wrote no code), so its line count is not comparable and is not ranked.

Reproduce (run results stay outside the checkout):

```bash
python evals/benchmark/run.py --selftest                     # every scorer tells good from bad, no agent
python evals/benchmark/run.py --split test --repeats 5 --model claude-sonnet-5-5 --effort low --budget 30
python evals/benchmark/run.py --summary <run directory>      # totals with 95% intervals
python evals/benchmark/run.py --verify <run directory>       # outputs still match evidence.json
```

A run starts only after the selftest passes: each good reference passes, each bad one and each decoy in `decoys.py` (the right shape, the wrong content) fails. A cell the provider refused for its credentials, or a `silverback` cell whose SessionStart hook never ran, stops the run before its row is kept. A cell that failed outside the agent's control (a non-zero exit, a timeout, no result) is reported apart, counted in no total, and run again on `--resume`. Each run writes `evidence.json` with hashes of the harness, the tasks, every arm's plugin files and every output. `--verify` finds a later change to an output; it is a tamper check, not a signature.

`--agent codex --model <id>` runs the trap tasks on Codex instead, with the `baseline` and `silverback` arms, each in its own scratch `CODEX_HOME` so no installed plugin leaks in; `--agent qwen --model <id>` does the same on Qwen Code, with a scratch home that holds only the Qwen login (written from Qwen's documentation, not yet run). The test split also holds tasks the tables above predate: two that fail an agent for asking instead of doing (`no_branch_question`, `asked_delete`), one that checks the agent opens the right module (`module_routing`), one with the trap in the third turn of a session (`late_trap`), and their counterpart that fails an agent for guessing where it had to ask (`hidden_intent`: two pricing proposals and no decision, with the deciding answer held by a simulated user who replies only to a question; Claude Code only). `--discrimination` flags a trap the baseline alone passes 90% of the time on every model: it measures nothing the ruleset adds and is a candidate to retire.
