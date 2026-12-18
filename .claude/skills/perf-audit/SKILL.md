---
name: perf-audit
description: Full performance audit of the blog (mikeyclarke.co.nz) — live response times, page weight, Core Web Vitals in headless Chrome on a throttled phone, SQL per page, post images, bundles and caching headers — reported as ranked fixes and compared with the last baseline. Use when the user asks for a performance, speed or page-weight audit or scan, asks why the site or a page is slow, or wants to check a performance fix landed.
---

# Performance audit

Measures the live site as readers get it, then the code behind it, and reports
what to fix first. Every number in the report comes from a script run in this
session, not from memory or from `baseline.md`.

## Ground rules

- **Production is read-only.** Only GETs (curl, headless Chrome) against
  `https://mikeyclarke.co.nz`. Never SSH to the server: the user runs server
  commands, so hand them the commands in section H of `checklist.md`.
- **Audit, don't fix.** Change no app code during an audit unless the user asks.
  Scripts in `scripts/` may be improved; say so in the report if you do.
- Run everything from the repo root (`~/Work/blog`). The local database is an
  older copy of production's: some posts and most quotation authors are missing
  locally, and a missing post gives a 500 (no `/404` CMS page locally).
- Dev-mode timings carry ~150 ms per request of Rails's file watcher. Take real
  response times from the live site (`x-runtime`), and use local runs for query
  counts and relative view/DB time.

## Procedure

Create one task per step and run independent steps in parallel.

1. **Server and HTML** — `.claude/skills/perf-audit/scripts/live_pages.sh`
   Rails time (`app ms` = x-runtime), TTFB, HTML size, protocol. Add any page a
   finding points at, e.g. `"/blog?page=8"`.
2. **What a reader experiences** — run both:
   - `bundle exec ruby .claude/skills/perf-audit/scripts/browser_metrics.rb`
   - `THROTTLE=1 PHONE=1 bundle exec ruby .claude/skills/perf-audit/scripts/browser_metrics.rb <urls>`
     with home, `/blog`, the newest post and the post with the heaviest first image (from step 4).
   LCP, FCP, CLS, render-blocking files, fonts really used, repeat-view refetches.
3. **Where the bytes go** — `ruby .claude/skills/perf-audit/scripts/page_weight.rb [urls]`
   Render-blocking files, totals by kind and host, heaviest files, cache headers.
4. **Post images** — `bin/rails runner .claude/skills/perf-audit/scripts/content_images.rb`
5. **Queries and render time** — `bin/rails runner .claude/skills/perf-audit/scripts/query_count.rb`
   (`VERBOSE=1` for every repeated query shape).
6. **Static checks** — work through `checklist.md` sections D–G (bundle
   composition, layout `<head>`, static images, caching headers, indexes).
7. **Server** — give the user the section H commands and read their output if
   they paste it back.
8. **Compare** with the latest section of `baseline.md`: for each open finding,
   is it fixed, better, unchanged or worse? Note new problems.

## Report

Lead with the reader's experience in one or two sentences, e.g. "On a phone
over slow 4G, home paints at 3.3 s and one post's LCP is 50 s."

Then a table of findings ranked by reader impact, one row each:

| # | Finding (with the number that proves it) | Fix | Effort | Who |
|---|---|---|---|---|

- **Who** is "code" (Claude can do it) or "server" (the user runs it).
- Mark each baseline finding *fixed*, *better*, *unchanged* or *worse*.
- Say plainly when an earlier finding turned out wrong or smaller than thought.
- Close with the 2–3 fixes worth doing next and offer to make them.

Finally, append a dated section to `baseline.md` with this run's key numbers
(the tables in its latest section show which) and the findings' new status.
Committing it is the user's call.

## Files

- `checklist.md` — every check: what, how, good threshold, and where it stood last time.
- `baseline.md` — dated results of each audit, newest last.
- `scripts/live_pages.sh` — live TTFB, Rails time, HTML size and cache header per page.
- `scripts/browser_metrics.rb` — headless Chrome: LCP, FCP, CLS, fonts, requests, repeat view.
- `scripts/page_weight.rb` — curl-based byte breakdown of one or more pages.
- `scripts/content_images.rb` — sizes and formats of images inside posts (database only).
- `scripts/query_count.rb` — SQL count, repeated shapes (N+1s), slowest shapes, view/DB time per page.
