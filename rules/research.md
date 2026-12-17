---
description: "Researching a fact, an estimate or a comparison on the web or in other sources outside the repository."
trigger: model_decision
---

# Research

Read this when researching a fact, an estimate or a comparison on the web or in other sources outside the repository: a price, a statistic, a benchmark, which option is better, whether a claim is true.

- State what evidence would settle the question and what would contradict a claim under review. Keep guesses out of the query.
- A query names the subject and the property asked about, never a value for it. Wrong: `<product> pricing $250 per seat`, `<library> removed in 3.0`. Right: `<product> pricing per seat`, `<library> changelog`. A number, version or cause in the query filters the results down to sources that agree with it.
- Fix what counts before searching: the population, the period, and which kinds of source qualify. Criteria changed after the results came in are named in the report with the reason, because a silent change is how the sample gets fitted to the answer.
- Run at least one query built to find the opposite of what the results so far say, and report sources that disagree side by side instead of picking one: the first consistent set of pages is a sample of what ranks, not of what is true.
- A figure about a whole population (a percentile, an average, "most") comes from a source that measured that population. Pages a search returns are the ones that publish their numbers, so a tail estimated from them is biased toward the middle; without a measuring source, give the range you saw and say what it leaves out.
- A number or quote in the answer traces to a page you opened. A search-result snippet, or a retelling of someone else's study, is a pointer: open the primary source and check the figure there, or mark it "from a snippet" or "secondhand".
- Cite primary sources beside the claims they support. Include exact queries for reproducible searches or when requested. Redact private terms.
- Too little data for the answer asked → say so and give what was found. A figure interpolated to fill the gap reads the same as a measured one.
- Delegated research passes on the question and the criteria, never your expected answer (`rules/subagents.md`).

Not a violation — leave these alone:

- A value the user gave or a claim under check: verifying "is it true that X costs 250" needs the claim's own terms. Search for where the claim comes from, and add one query without the value.
- An identifier you observed and did not guess: the exact error text, the version the lockfile pins, a name printed in a log.
- A lookup with one authoritative answer (a documented flag, a function signature): open the documentation and read it, with no criteria block or query list.
