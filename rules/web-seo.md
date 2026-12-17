---
description: "Building or auditing public web pages."
trigger: model_decision
---

# Web SEO essentials

Read this when building, modifying, or auditing public-facing web pages.

## Indexability first

- Before any other SEO work, verify the page can be indexed: no accidental `noindex`, no robots.txt block, canonical not pointing elsewhere. An unindexable page makes everything else moot — if blocked, lead the report with that.
- `Disallow` in robots.txt and `noindex` do not combine: a disallowed page is never fetched, so its `noindex` is never read, and the URL can still be indexed from inbound links. To drop a page from the index, let it be crawled and serve `noindex`; use `Disallow` to save crawl budget on URLs whose indexing does not matter.
- Compare the initial response with the rendered page. Verify that crawlers can reach the main content, links and metadata. Use server rendering or prerendering when required for discovery.

## Head

- Give each page a unique, descriptive title and a useful summary. Check truncation on target surfaces without imposing a character quota.
- No meta keywords tag (dead).
- `<meta charset="utf-8">` early in `<head>`; `<meta name="viewport" content="width=device-width, initial-scale=1">`; `<html lang>` with a valid BCP-47 tag.
- Self-referencing `<link rel="canonical">` on every indexable page, so URL variants don't split ranking signals as duplicates.
- Shareable pages get `og:title`, `og:description`, `og:image` (1200×630) plus Twitter Card tags.
- No synchronous render-blocking `<script>` in `<head>` — use `defer`/`async`/`type="module"`; set `font-display` on webfonts.

## Content structure

- Exactly one H1; H2–H4 nest without skipping levels; headings describe content, not keyword strings.
- Descriptive anchor text (never "click here"); no orphan pages — everything reachable from nav or a hub. Prefer subfolders over subdomains (authority consolidates).
- JSON-LD in `<script type="application/ld+json">` matched to page type: Organization/WebSite sitewide; Article, Product, FAQPage, BreadcrumbList where applicable.
- Mark up only content visible on the page and validate it — mismatched markup risks a structured-data penalty from the search engine.
- Write for people: no keyword stuffing, doorway/thin templated pages, hidden text, or separate AI-targeted content.
- Answer the reader's question directly. Avoid arbitrary word quotas or special markup solely for AI summaries.

## Images

- Always `width`/`height` (or `aspect-ratio`) to prevent CLS; `srcset`/`sizes` for responsive; modern formats via `<picture>` (AVIF → WebP → JPEG/PNG fallback).
- `loading="lazy"` below the fold only; never lazy-load the LCP image — preload it.
- Describe an image's purpose in context. Use `alt=""` for decoration, name the action for functional images and give complex diagrams a text equivalent.

## Site level

- XML sitemap of canonical indexable URLs only, referenced from robots.txt; `lastmod` reflects real content changes.
- Never block CSS/JS assets needed for rendering — a crawler that can't render the page can't evaluate it as users see it.
- AI-crawler policy (GPTBot, ClaudeBot, PerplexityBot, Google-Extended) is an explicit decision — blocking prevents AI citation.
- For localized variants publish reciprocal `hreflang` links including each page itself. Use `x-default` for a fallback when appropriate.
- Use permanent redirects (301 or 308) for permanent moves. Use 308 when the method and body must survive. Avoid chains and loops.
- No full-screen interstitials or overlays covering main content on first paint — mobile ranking penalty; show dialogs after interaction.
- Core Web Vitals, field data at p75: LCP ≤ 2.5s, INP ≤ 200ms, CLS ≤ 0.1. Lab Lighthouse is diagnostic only — never present a lab number as a field result.
- Consolidate equivalent tracking variants. Decide which facets deserve independent indexing. Canonicalize only equivalent content and allow crawling where a crawler must see `noindex`.
