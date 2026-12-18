#!/usr/bin/env bash
# Times the live site's public pages as a reader's browser gets them.
#
#   .claude/skills/perf-audit/scripts/live_pages.sh                    # default pages
#   .claude/skills/perf-audit/scripts/live_pages.sh /blog "/blog?page=8"
#   BASE=http://localhost:3000 .claude/skills/perf-audit/scripts/live_pages.sh
#
# Per page: status, median of 3 runs for connect+TLS, time to first byte and
# Rails's own time (x-runtime), then gzip and raw HTML size. TTFB minus x-runtime
# is network and Passenger; x-runtime is the app. Read-only GETs, nothing else.
set -euo pipefail

BASE=${BASE:-https://mikeyclarke.co.nz}
RUNS=${RUNS:-3}
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

if [ $# -gt 0 ]; then
  PATHS=("$@")
else
  latest_post=$(curl -s "$BASE/blog" | grep -o 'href="/blog/[0-9]\{4\}/[0-9]*/[^"]*"' | head -1 | sed 's/href="//;s/"$//')
  latest_work=$(curl -s "$BASE/work" | grep -o 'href="/work/[0-9]\{4\}/[0-9]*/[^"]*"' | head -1 | sed 's/href="//;s/"$//')
  PATHS=(/ /blog "/blog?page=5" "/blog?category=Advice" "/blog?q=love" "$latest_post" /reviews "/reviews?type=advice"
         /the-sex-commandos-thwart-the-third-vaginal-apocalypse
         /the-sex-commandos-thwart-the-third-vaginal-apocalypse/part-one-the-knights-of-raw-phwoar
         /about /press /faq /landing /work "$latest_work")
fi

median() { sort -n | awk '{a[NR]=$1} END {print a[int((NR+1)/2)]}'; }

proto=$(curl -s -o /dev/null --http2 -w '%{http_version}' "$BASE/")
printf 'Base %s  protocol HTTP/%s\n\n' "$BASE" "$proto"
printf '%-52s %4s %8s %8s %8s %8s %8s  %s\n' path code "tls ms" "ttfb ms" "app ms" "gzip KB" "raw KB" cache-control
for path in "${PATHS[@]}"; do
  [ -z "$path" ] && continue
  : > "$TMP/runs"
  for _ in $(seq "$RUNS"); do
    curl -s -o /dev/null -D "$TMP/h" -H 'Accept-Encoding: gzip, br' \
      -w '%{time_appconnect} %{time_starttransfer} %{http_code} %{size_download}\n' "$BASE$path" >> "$TMP/runs"
    awk 'tolower($1)=="x-runtime:" {print $2+0}' "$TMP/h" >> "$TMP/rt"
  done
  tls=$(awk '{print $1*1000}' "$TMP/runs" | median)
  ttfb=$(awk '{print $2*1000}' "$TMP/runs" | median)
  code=$(tail -1 "$TMP/runs" | awk '{print $3}')
  gz=$(tail -1 "$TMP/runs" | awk '{print $4/1024}')
  app=$( (tail -"$RUNS" "$TMP/rt" 2>/dev/null || true) | awk '{print $1*1000}' | median)
  raw=$(curl -s -o /dev/null -w '%{size_download}' "$BASE$path" | awk '{print $1/1024}')
  cc=$(awk 'tolower($1)=="cache-control:" {$1=""; print}' "$TMP/h" | tr -d '\r' | sed 's/^ //')
  printf '%-52s %4s %8.0f %8.0f %8.0f %8.1f %8.1f  %s\n' "${path:0:52}" "$code" "$tls" "$ttfb" "${app:-0}" "$gz" "$raw" "$cc"
  : > "$TMP/rt"
done
