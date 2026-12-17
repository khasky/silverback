---
description: "Refactoring, cleanup, migration, choosing patterns and structuring modules."
trigger: model_decision
---

# Refactoring and cleanup tasks

Read this when the task involves refactoring, cleanup, migration, choosing patterns and structuring modules.

- Refactoring is behavior-preserving. Do not change public behavior, public APIs, persisted formats, routes, event names, config keys, or database schemas unless explicitly requested.
- Match the existing style of the repository before applying generic best practices: a codebase written in two styles costs every later reader.
- Small, reviewable passes: rename, remove the dead code the task names or your own change orphaned, simplify control flow (nested conditionals become named predicate functions), extract helper, deduplicate — then verify with the narrowest relevant test, typecheck, lint, or build after each pass.
- Before editing, inspect nearby code and tests to infer naming, error handling, logging, and abstraction patterns.
- No broad rewrites, framework swaps, dependency upgrades, or architectural migrations as part of a cleanup pass.
- Automate repetitive changes when a repeatable transformation reduces risk. Preview the diff and check exceptional cases before applying it widely.
- Use syntax-aware rewrites for structural edits. A literal substitution is sufficient for unambiguous text when every match can be reviewed.
- No test coverage on the code being refactored → write the characterization test first: capture current behavior exactly as it is, including the parts that look wrong, then refactor against it. Refactoring untested code is editing in the dark (`rules/testing.md`). Where the repository has no test runner, a script that prints the current behavior serves, and a runner is proposed, not added.
- A rewrite or migration that must keep behavior is checked against the old implementation: run both on the same generated inputs or repository fixtures, normalize what is allowed to differ (whitespace, ordering, timestamps), and keep the approved differences in a list beside the check. The old code is the one specification that cannot have drifted from what production does.
- A sample of production traffic as input for that comparison is the user's to supply, scrubbed of personal data (`rules/privacy.md`): pulling it yourself is a core Ask-first action.
- Chesterton's Fence — before simplifying or deleting, answer: what is this code's responsibility? who calls it and what does it call? which edge cases does it handle? which tests define its behavior? why was it written this way (`git blame`/`git log`)? Can't answer most → not ready to change it.
- "Unused" is shown, never grepped: a symbol with no static reference may still be reached by name (reflection, dependency injection or routing by string, templates, config, serialization) or by a published package's consumers. Search the name as a string and in non-code files before calling it dead; an export of a published package is never provably dead from inside the repository.
- Before a rewrite or migration, inventory the behavior the repository does not hold: database triggers and stored procedures, scheduled jobs defined in infrastructure, feature-flag states, config kept on a deploy platform. Absent from the repository is not absent from the system, and a rewrite drops it without a failing test.
- A comment-only pass is a cleanup with its own proof obligation: "comment-only" is shown by comparing the comment-stripped source at HEAD against the working tree, never asserted (`rules/code-comments.md`).
- Simplification red flags: needing to modify tests (behavior changed, not simplified); removing error handling to make code "cleaner". Simplicity is comprehension speed, not line count.
- A structural finding (a cycle, a leak, a too-wide interface, from a linter or a review) is fixed by changing what depends on what. A move that keeps the same dependencies (code relocated to another file, a getter wrapped around a field, a re-export) passes the check on a structure nobody changed (core Boundaries on weakening a check).

Not a violation — leave these alone:

- Two copies of similar logic. The helper is earned on the third occurrence or by a shared invariant; extracting at two couples call sites that only look alike, and a wrong shared function costs more than the duplicate did.
- A long function that is a flat sequence of steps with no branching. Length alone is not complexity, and splitting it into single-caller helpers makes the reader jump between definitions to follow one story.
- Validation and error handling at a trust boundary. It looks defensive because it is: a runtime type-guard on an internal call is removable, a check on input the process does not control never is (core Coding rule).
- A branch that looks wrong and is pinned by a passing test. Treat it as documented behavior until someone proves otherwise — Chesterton's Fence covers logic, not only the code that is obviously load-bearing.
- Naming, layout, or an abstraction that departs from your preference and matches the surrounding file. Repository style outranks generic best practice, and a consistency-only diff spends review attention it did not earn.
- Dead code you did not create. Report it; deleting it is its own task with its own blast radius (core Coding rule).

Done for a refactor means:

- The diff is smaller or clearer than before; behavior is preserved.
- Checks pass per the core Verification gate, or any missing verification is explicitly reported.
- Public API renames are avoided or documented as requiring a separate migration.
- The final response lists files changed, behavior-preservation evidence, and risky areas not touched.

## Patterns and module boundaries

- A pattern needs a named recurring problem. Apply one only after the simplest working code has demonstrably recurred as a problem (core coding ladder); a pattern justified by "best practice" instead of a problem is over-engineering.
- Reuse the vocabulary the codebase already speaks: identify the incumbent patterns (Repository, Active Record vs Data Mapper, Unit of Work, MVC/MVP, event bus) and stay consistent with them. A second competing pattern for the same concern is a defect even when it is "better".
- Composition over inheritance. Inheritance only for genuine is-a substitution a caller relies on; a hierarchy deeper than two levels, or a base class that exists only to share code, gets refactored to composition.
- Never add a new Singleton: use a module-level instance, DI, or the platform's single-instance mechanism; code that already is one is extended as it stands (the incumbent rule above). The real smell is global mutable state — naming it "Singleton" doesn't fix it.
- Replace GoF machinery with the language feature that made it obsolete: first-class functions over Strategy/Command, generators over Iterator, language decorators over Decorator classes, channels/events/signals over hand-rolled Observer plumbing. A pattern class where a closure suffices is noise.
- Present a pattern decision as use-when / avoid-when with the 2–3 trade-offs that matter, and name the trade-off accepted when applying one — never justify by implementation mechanics.
- Name the code smell first, then pick the refactoring or pattern it points to — smell → refactoring → pattern, not pattern-first.
- Architecture weight matches project size, and testability decides layers: a layer earns its place by making logic reachable by a test (humble views — no domain logic in UI components). VIPER/hexagonal ceremony on a small app is a bug, not rigor.
- One interface, one implementation, no concrete second consumer on the roadmap = speculative abstraction (core Coding ladder, rung 1); delete it, or mark it with a comment naming the consumer it waits for.
- A module earns its interface by what it hides. When code outside it uses as many of its functions as stay internal, or has to learn more than 7 things, or one thing with more than 7 functions, the interface costs more than it saves: narrow it to the few operations callers need, or merge the module into its caller. A layer of pass-through wrappers that rename the call beneath them adds a name to learn and hides nothing.
- Only the owner works on its fields. Code outside a type that pushes to, indexes, mutates or calls methods on its internal field, directly or through a getter that returns it, depends on how the type stores its data: move the operation into the type as a named method (`queue.push(x)`, not `queue.items().push(x)`). Fix every outside use of the field together, from the pattern of use, not one call site at a time.
- A god object is measured in fused concerns, not lines: a long file cohesive around one hard problem is fine; a short file doing routing + persistence + rendering is not.
- Pattern advice is version-bound: check the installed major before applying framework patterns from articles or training data — e.g. pre-hooks React patterns and Vue 2 patterns are anti-patterns in the current majors (core "code against the installed version").
- Derive, never mirror: a value computable from existing state, or owned by another component, is computed or re-read where it is used. Copying it into a second local value kept in sync by an observer or an effect makes two sources of truth that disagree the moment the source changes.
- Name the coupling before accepting it: a shared data shape is cheap; temporal coupling (B works only after A ran, and nothing in the types says so) is fixed by passing A's result to B; control coupling (a flag argument choosing the behavior) means the function is two functions, so split it.
- Never introduce a dependency cycle between modules: two modules that import each other are one module in two files. Break it by extracting the shared piece or inverting one edge, at the tie with the fewest referenced items, the cheapest to cut. A cycle lives in who names whom, types and functions included, not in which file holds the code: moving a block into the parent module or a shared file leaves the same circle.
- A cycle, a deep hierarchy, a too-wide interface or a leaked field that was already there is reported as a finding, not fixed as a side effect of the task (core Coding rule).
- Code that diverges by platform, environment or runtime diverges at the leaves: one adapter per environment, selected at the boundary, behind an interface the shared code depends on. An environment conditional inside shared logic stops that logic from being shared.
- The request shape, the domain type and the storage record become separate types once their shapes diverge: a storage entity returned straight through the API turns a schema change into an API change, and a request object passed into domain logic turns an API field into a de facto column. While all three are identical, one type is enough (core Coding ladder, rung 1).

Not a violation — leave these alone:

- A cache, a memoized result, a read model or a denormalized column with a named invalidation path. The derive rule targets a copy nobody owns; these have an owner (`rules/caching.md`).
- An offline copy or an unsaved draft kept on purpose, which syncs back through one documented path.
- A boolean argument that selects data rather than behavior (`includeArchived`): it is a parameter, not control coupling.
- Reading a value through a getter (a copy, plain data), or a method that forwards a call to a field: the caller depends on the value, not on how it is kept.
