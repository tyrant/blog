# Audit baselines

Newest last. Each section records one audit's key numbers and the status of
every finding, so the next audit can say what changed.

## 2026-12-18 — first full audit (live at 96e42c06)

### Live server (`live_pages.sh`, from NZ, median of 3)

| Page | app ms | TTFB ms | gzip KB | raw KB |
|---|---|---|---|---|
| `/` | 120 | 324 | 18.4 | 100 |
| `/blog` | 73 | 264 | 6.9 | 29 |
| `/blog?q=love` | 113 | 324 | 7.0 | 29 |
| newest post | 163 | 428 | 20.0 | 100 |
| `/reviews` | 53 | 260 | 7.8 | 41 |
| series / part pages | 48–56 | 267–270 | 14 | 85 |
| `/about`, `/faq`, `/landing` | 9–14 | 194–210 | 3.5–4.5 | 11–16 |
| `/blog?page=8` | 105 | 248 | **648** | **874** |
| `/blog/2024/1/tell-me-you-have-a-wife-i-am-your-wife` | 228 | 363 | **659** | **942** |

HTTP/1.1 only. HTML, CSS and JS gzipped; no brotli.

### Reader experience (`browser_metrics.rb`, Chrome 159)

| Page | Desktop LCP | Phone + slow 4G FCP | Phone + slow 4G LCP | CLS |
|---|---|---|---|---|
| `/` | 1.6 s (cold DNS/TLS) | 3.3 s | 3.3 s | 0.009 |
| `/blog` | 0.35 s | 2.5 s | 4.5 s | 0.000 |
| newest post (98 KB hero) | 0.42 s | 3.8 s | 3.8 s | 0.000 |
| `/blog/2026/6/on-217-gorgeous-male-strippers-…` (9.5 MB PNG hero) | — | 2.8 s | **50.6 s** | 0.018 |

On the phone run, `application.js` took 2.1–2.4 s to download, blocking first paint.
Repeat views refetched 0 files. Fonts used: Inter 400/600/800, Racing Sans One,
Chuck Five. Declared, never downloaded: Atkinson Hyperlegible, Lexend (reading
settings), Great Vibes, Amazon Ember (34 faces).

### Page weight (`page_weight.rb`, desktop, over the wire)

| Page | First view | Lazy images on top | JS | Eager images |
|---|---|---|---|---|
| `/` | 906 KB | 1,785 KB | 307 KB (app 140, gtag 167) | 363 KB |
| `/blog` | 765 KB | 583 KB | 307 KB | 232 KB |
| newest post | 930 KB | 1,170 KB | 307 KB | 385 KB |
| 9.5 MB-hero post | 10,330 KB | 1,321 KB | 307 KB | 9,784 KB |

### Code

- `application.js`: 698 KB raw / 142 KB gzip, unminified (94 KB gzip minified).
  jQuery 252 KB raw, Turbo 181, Alpine 91, Stimulus 82, UJS 22.
- `application.css`: 163 KB raw / 24 KB gzip (22 KB minified).
- Queries (local): post page 37, home 21, /blog 22, others 1–9. Max query shape 14 ms.
- Post images (local DB): 403 ActiveStorage images, 279 MB; 106 of 334 first
  images over 300 KB; PNG median 1.5 MB; 0 lazy; 1 with dimensions.

### Findings

| # | Finding | Fix | Effort | Who | Status |
|---|---|---|---|---|---|
| 1 | Post pages serve original uploads: 9.5 MB PNG hero gives LCP 50.6 s on a phone; 106 posts open with an image over 300 KB | Render content `<img>`s through a WebP variant (~1400 px cap) with width/height, lazy after the first, `fetchpriority="high"` on the first; pre-make in the thumbnails job | Medium | code | open |
| 2 | `application.js` blocks first paint (~2.2 s on slow 4G): unminified, no `defer`, carries jQuery + UJS that no public page uses | `defer: true`; esbuild `minify: true` (142→94 KB); separate public entry without jQuery/UJS | Small, then medium | code | open |
| 3 | 846 KB base64 image inline in "Reveal your wife? I AM your wife!": that page 942 KB, `/blog?page=8` 874 KB, and a 1-in-19 chance in any post's "Best of 2024" sidebar pick | Re-upload the image as a file in the admin; make cards ignore `data:` srcs | Small | user + code | open |
| 4 | Oversized static images: `kissy-transparent.png` 700×700 140 KB eager on every page (and favicon); `4-praetorian-thumb.jpg` 1410×2250 617 KB | Resize kissy (~160 px, ~10 KB) and the Part 4 thumb (220×351 like the others) | Small | code | open |
| 5 | Substack avatars already on substackcdn.com skip the 96 px resize: 80–407 KB each, 570–790 KB per page | Rewrite `substackcdn.com/image/fetch/` URLs to `w_96,h_96,c_fill` in `QuotationBylineComponent#photo_src` | Small | code | open |
| 6 | Each ActiveStorage image costs a Rails redirect (0.18–0.96 s) plus a new S3 connection, queued 6 at a time on HTTP/1.1; the LCP image on home and /blog is one | Short term: preload or `fetchpriority` the LCP image. Longer: public S3/CloudFront URLs | Medium–large | code + server | open |
| 7 | nginx: HTTP/1.1 only; no cache-control on `/assets` and `/fonts` (heuristic caching hides it until just after a deploy); Chuck Five is a 43 KB uncompressed OTF | `http2` on the listener; `expires max` + `immutable` for `^/(assets|fonts)/`; gzip `font/otf` or ship WOFF2 | Small | server | open |
| 8 | Render-blocking `fonts.cdnfonts.com` CSS for Amazon Ember (unused): an extra connection, ~170 ms on slow 4G | Remove the link; drop Great Vibes from the Google Fonts URL | Tiny | code | open |
| 9 | Post page is the slowest server page (163 ms, 37 queries): one `ORDER BY RANDOM()` per year for the sidebar, tag N+1 via `work?` | Fine for now; cache the yearly picks if it grows | Small | code | watch |
| 10 | gtag.js 167 KB, async | Note only (GA4 is in use) | — | — | accepted |

Earlier notes corrected by this audit:
- "/blog parses HTML per card" costs ~0.5 ms per card. Not a problem.
- "Two unused fonts load": their font files never download. Only the
  fonts.cdnfonts.com stylesheet costs anything (finding 8).

## 2026-12-18 (afternoon) — after the first fixes (live at ee3446f3)

Not a full audit: the reader-experience numbers after fixes 2 (defer, minify),
3 (code side), 4, 5 and three follow-ups.

| Page | Phone + slow 4G FCP | Phone + slow 4G LCP |
|---|---|---|
| `/` | 0.8–1.2 s (was 3.3) | 3.2–3.3 s (was 3.3) |
| `/blog` | 0.6 s (was 2.5) | 2.65 s (was 4.5) |
| newest post | 0.8 s (was 3.8) | 2.25 s (was 3.8) |

`/blog?page=8` 6.6 KB gzip (was 648). `application.js` 94 KB gzip, deferred.

What deferring taught us:
- Deferring `application.js` alone made home's LCP worse (3.3 s to 4.2 s).
  With nothing blocking, every image and gtag.js started at once and split
  the 1.6 Mbps with the lead picture. Fixed with `fetchpriority="high"` on the
  lead picture, `loading="lazy"` on the irritate modal's two pictures (94 KB,
  hidden but downloaded on every page), and fetching gtag.js after `load`.
- Alpine-hidden elements show until the deferred bundle runs, so
  `[x-cloak] { display: none }` is in the CSS and the modal carries `x-cloak`.
  Anything new hidden with `x-show` needs `x-cloak` too.

| # | Status |
|---|---|
| 1 | open |
| 2 | better: deferred and minified; a public entry without jQuery/UJS is still open |
| 3 | better: cards skip `data:` images; the post page stays ~890 KB until its image is re-uploaded in the admin (user) |
| 4 | fixed |
| 5 | fixed |
| 6 | better: home's lead picture has `fetchpriority="high"`; the redirect hop remains |
| 7 | open (server) |
| 8 | open |
| 9 | watch |
| 10 | fixed: gtag.js is fetched after `load`; the `page_view` still arrives |

## 2026-12-18 (evening): after finding 1, the digest fix, srcset, fonts and HTTP/2 (live at c0d72f09)

Measured with `THROTTLE=1 PHONE=1`, two runs each. Headless Chrome on a Mac
won't open a window narrower than 500 px, so "phone" here (and in every
earlier section) is really 500 px wide at 1×. Comparisons between sections
hold; absolute numbers are a little kind to phones.

| Page | FCP | LCP |
|---|---|---|
| 9.5 MB-PNG post | 1.1–1.3 s (was 2.8 this morning) | 2.15–2.45 s (was 50.6 this morning, 3.1 at noon) |
| `/` | 0.73–0.76 s | 3.05–3.15 s (was 3.2–3.3) |
| `/blog` | 0.6–0.7 s | 2.6–2.7 s (was 2.65) |
| newest post | 0.9–1.0 s | 1.2–1.3 s (was 2.25) |

What changed and what it taught us:
- Post-body pictures are WebP copies (`PostContentImages`) with a srcset of
  800/1200/1400 px. In Chrome, 2× phones and 1× desktops take 800, 3× phones
  up to 430 px wide take 1200, and 2× desktops take 1400. A 1050 px middle copy
  was useless: a 3× phone needs ~1074 px and Chrome won't go under.
- Pre-made copies were never used until 6c92aa78. `format: :webp` became
  `"webp"` in the URL's JSON, so the job's copy and the reader's request had
  different variant digests. Use string values in variant settings; the specs
  check that the digests match. A fast repeat request proves nothing: check
  first requests on pictures nobody has opened.
- After the fix, a redirect for an existing copy takes ~15–40 ms of server time (it was
  0.18–0.96 s). 145 of 147 phone/full copies on unopened posts were under 100 ms.
- nginx 1.24 now has `listen 443 ssl http2;` (it applies to every site on
  the port, hence "protocol options redefined" warnings) and an
  `expires max` + `immutable` block for `/assets/`.

| # | Status |
|---|---|
| 1 | fixed: WebP copies with srcset, pre-made by `PostThumbnailsJob` |
| 2 | better (unchanged since noon) |
| 3 | better: waiting for the user's re-upload |
| 6 | mostly fixed: the redirect is ~20 ms; the hop itself remains (direct S3 links judged not worth it) |
| 7 | mostly fixed: HTTP/2 and `/assets` caching done; `/fonts` caching and OTF gzip open |
| 8 | fixed: the Amazon Ember CSS is gone (Great Vibes stays: three components use it) |
| 9 | watch |
| — | new: home's LCP (~3.1 s) is the lead card picture, 1100×620 with no srcset |
