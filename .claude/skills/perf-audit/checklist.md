# Performance checklist

Each check gives how to run it, what good looks like, and where it stood at the
last audit (see `baseline.md` for the numbers). Thresholds are for a phone on
slow 4G unless stated.

## A. Server and HTML (`scripts/live_pages.sh`)

- **A1 Rails time.** `app ms` (x-runtime) under 200 ms on every page.
  *Last: 9–163 ms; the post page is slowest.*
- **A2 TTFB.** Under 400 ms warm from NZ. *Last: 166–428 ms.*
- **A3 HTML size.** Gzip under ~25 KB. A page far above its neighbours has
  something embedded, usually a `data:` image. *Last: `/blog?page=8` 648 KB and
  one post 659 KB, from one inline image.*
- **A4 Protocol.** HTTP/2 negotiated. *Last: HTTP/1.1 only.*

## B. Reader experience (`scripts/browser_metrics.rb`, `THROTTLE=1 PHONE=1`)

- **B1 LCP** under 2.5 s. *Last: home 3.3 s, /blog 4.5 s, a post with a 9.5 MB PNG 50.6 s.*
- **B2 CLS** under 0.1. *Last: 0.000–0.018.*
- **B3 FCP** under 1.8 s. *Last: 2.5–3.8 s, held back by `application.js` (~2.2 s to download).*
- **B4 Render-blocking files.** Only the app's CSS (and font CSS that's used).
  *Last: app CSS, app JS, Google Fonts CSS, fonts.cdnfonts.com CSS.*
- **B5 Fonts.** "Fonts used" are only the design's: Inter 400/600/800, Racing
  Sans One, Chuck Five. Families declared but never downloaded cost CSS only;
  Atkinson Hyperlegible and Lexend are reading-settings options and are fine.
- **B6 Repeat view.** 0 own files refetched. *Last: 0 (heuristic caching; see F1).*

## C. Page weight (`scripts/page_weight.rb`)

- **C1 First view** under ~1 MB. *Last: home 906 KB, /blog 765 KB, newest post 930 KB.*
- **C2 No eager image over 200 KB**, no image of any kind over ~300 KB.
- **C3 Images carry width and height** (stops layout shift).
- **C4 Lazy loading.** Below-the-fold images `loading="lazy"`; the first or LCP
  image not lazy, ideally `fetchpriority="high"`.
- **C5 Third-party hosts.** Expect Google Fonts, googletagmanager (async),
  substackcdn (avatars). Anything new needs a reason.
- **C6 Avatars.** Quotation author photos about 3–10 KB each (fetched at 96 px).
  *Last: photos already on substackcdn.com skip the resize, 80–407 KB each.*

## D. JS and CSS bundles

- **D1 Minified.** `grep -n minify config/esbuild.config.js` and the Tailwind
  build script in `package.json`. *Last: neither minified (JS 142 KB gzip; 94 KB minified).*
- **D2 Composition.**
  `npx esbuild app/javascript/application.ts --bundle --format=iife --analyze --outfile=/tmp/perf-app.js`
  *Last: jQuery 37%, Turbo 27%, Alpine 13%, Stimulus 12%, UJS 3%. No public
  page uses jQuery or UJS; Alpine drives the modal and the NSFW tooltip. The
  admin layout also loads `application.js`, so split public and admin entry
  points rather than deleting jQuery.*
- **D3 Script loading.** `javascript_include_tag` in `app/views/layouts/*.html.erb`
  has `defer: true` (Turbo works with deferred scripts). *Last: no defer.*
- **D4 CSS.** Gzip around 24 KB; minifying saves under 2 KB, so low value.

## E. Images

- **E1 Post content images** (`scripts/content_images.rb`). Post pages serve
  each image's original upload. Good: served through a WebP variant capped
  around 1400 px, with width/height and lazy loading after the first.
  *Last: 106 of 334 first images over 300 KB; PNG median 1.5 MB, max 10.8 MB;
  0 of 403 lazy; 1 of 403 with dimensions.*
- **E2 Inline `data:` images.** None. *Last: one, 846 KB, in
  `/blog/2024/1/tell-me-you-have-a-wife-i-am-your-wife`; its cards embed it too.*
- **E3 Card thumbnails** are WebP variants made on save (since 8 Dec 2026).
- **E4 Static images** in `app/assets/images` near their displayed size:
  `for f in app/assets/images/*; do printf "%-36s %8d B " "$(basename "$f")" "$(wc -c < "$f")"; sips -g pixelWidth -g pixelHeight "$f" | awk '/pixel/{printf "%s ", $2}'; echo; done`
  *Last: `kissy-transparent.png` 700×700, 140 KB, eager on every page and the
  favicon; `4-praetorian-thumb.jpg` 1410×2250, 617 KB (the other part thumbs are
  220×351, ~55 KB).*

## F. Caching and delivery

- **F1 Fingerprinted assets.** `curl -sI https://mikeyclarke.co.nz$(curl -s https://mikeyclarke.co.nz/ | grep -o '/assets/application-[0-9a-f]*\.js' | head -1)`
  Good: `cache-control: public, max-age=31536000, immutable`. nginx serves
  `/assets` itself, so Rails's `public_file_server.headers` never applies.
  *Last: no cache-control or expires; only ETag and Last-Modified.*
- **F2 Fonts.** `curl -sI https://mikeyclarke.co.nz/fonts/ChuckFive-Regular.otf`
  Good: long cache, WOFF2 or compressed. *Last: 43 KB uncompressed OTF, no cache header.*
- **F3 Image redirect hop.** Every ActiveStorage image goes through a Rails
  redirect to a signed S3 link:
  `curl -s -o /dev/null -L -w '%{time_redirect}s hop, %{time_total}s total\n' https://mikeyclarke.co.nz<representation path>`
  *Last: 0.18–0.96 s per hop before the S3 fetch even starts.*
- **F4 S3 objects.** New uploads and variants carry `public, max-age=31536000`
  (config/storage.yml); older originals have none.
- **F5 Compression.** HTML, CSS and JS gzip on (`content-encoding: gzip`). Brotli would save ~15% more.

## G. Database and Ruby (`scripts/query_count.rb`)

- **G1 Queries per page** under ~25 and no repeated shape run 3+ times, apart
  from accepted ones. *Last: post page 37 (6× `ORDER BY RANDOM()` per year for
  the sidebar, 8× tags via `work?`, 7× blob lookups); home and /blog 21–22
  (11–12× blob lookups, ~0.5 ms each).*
- **G2 No query shape over 10 ms** on a page. *Last: max 14 ms locally.*
- **G3 Indexes.** At a few hundred rows per table, missing indexes don't matter
  yet. Recheck when `comfy_blog_posts` passes ~5,000 rows. The polymorphic
  `*_id` columns are already indexed behind their `*_type` column.
- **G4 Card rendering.** Each post card parses its HTML with Nokogiri 2–3 times;
  measured at ~0.5 ms per card because posts average 4.5 KB. Fine.

## H. Server (the user runs these; Claude doesn't SSH)

Hand these over as one block:

```bash
ssh noob@168.144.167.177 'free -m; echo; ps -eo pid,rss,etime,cmd --sort=-rss | head -15'
ssh -t noob@168.144.167.177 'sudo passenger-status; sudo passenger-memory-stats | tail -25'
ssh -t noob@168.144.167.177 'sudo nginx -T 2>/dev/null | grep -n -E "listen|http2|gzip|brotli|expires|add_header|location|passenger_(max_pool|min_instances)"'
```

- **H1 Memory.** Free plus cache above ~300 MB; no stale `rails c` or Chrome processes.
- **H2 Passenger.** Pool size fits 2 GB (each app process ~150–250 MB); requests not queueing.
- **H3 nginx.** `http2` on the 443 listener; an `expires max` / `immutable`
  block for `^/(assets|fonts)/`; `gzip_types` covering `font/otf` and `image/svg+xml`.
