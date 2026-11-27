#!/usr/bin/env bash
# Runs the shopper journey at fixed arrival rates and records latency plus container CPU.
# Usage: loadtests/battery.sh <label>   (e.g. before, after)
# Output: results/battery-<label>.csv and one k6 JSON summary per rate.
set -euo pipefail
cd "$(dirname "$0")/.."
LABEL=${1:?label}
RATES=${RATES:-"10 20 40 60 80"}
DUR=${DUR:-60s}
OUT=results/battery-$LABEL.csv
echo "rate,achieved_rate,failed_pct,dropped,home_p95,add_p50,add_p95,add_p99,basket_p50,basket_p95,basket_p99,sql_cpu_pct,web_cpu_pct" > "$OUT"

for RATE in $RATES; do
  STATS=$(mktemp)
  ( while true; do docker stats --no-stream --format '{{.Name}},{{.CPUPerc}}' eshop-lab-web-1 eshop-lab-sqlserver-1; done > "$STATS" ) &
  SP=$!
  k6 run -q -e PROFILE=constant -e RATE="$RATE" -e DUR="$DUR" -e OUT="results/battery-$LABEL-$RATE.json" loadtests/shop.js > /dev/null 2>&1 || true
  kill $SP 2>/dev/null || true
  SQL=$(awk -F, '/sql/ {gsub("%","",$2); s+=$2; n++} END {printf "%.0f", n? s/n : 0}' "$STATS")
  WEB=$(awk -F, '/web/ {gsub("%","",$2); s+=$2; n++} END {printf "%.0f", n? s/n : 0}' "$STATS")
  rm -f "$STATS"
  node -e '
    const d = require("./results/battery-'"$LABEL"'-'"$RATE"'.json").metrics;
    const v = (k, s) => d[k] ? d[k].values[s].toFixed(0) : "";
    console.log(['"$RATE"', d.iterations.values.rate.toFixed(1), (d.http_req_failed.values.rate*100).toFixed(2),
      d.dropped_iterations ? d.dropped_iterations.values.count : 0,
      v("t_home","p(95)"), v("t_add_to_basket","p(50)"), v("t_add_to_basket","p(95)"), v("t_add_to_basket","p(99)"),
      v("t_basket","p(50)"), v("t_basket","p(95)"), v("t_basket","p(99)"), '"$SQL"', '"$WEB"'].join(","));
  ' >> "$OUT"
  tail -1 "$OUT"
  sleep 10
done
