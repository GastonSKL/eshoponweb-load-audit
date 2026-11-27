#!/usr/bin/env bash
# Full before/after comparison: 3 repetitions of the battery on the original app, then the same
# on the fixed app (branch perf/buyerid-indexes). Requires the lab running, seeded, with the
# original app deployed and the latency toxics set (lab/latency.sh).
set -euo pipefail
cd "$(dirname "$0")/.."
export RATES=${RATES:-"20 40 60 80 120"}
count() { (cd lab && MSYS_NO_PATHCONV=1 docker compose exec -T sqlserver /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -P '@someThingComplicated1234' -C -h -1 -Q "SET NOCOUNT ON; SELECT COUNT(*) FROM [Microsoft.eShopOnWeb.CatalogDb].dbo.Baskets" | tr -d ' \r'); }

echo "before: baskets at start $(count)"
for r in 1 2 3; do echo "== before r$r"; bash loadtests/battery.sh "lat-before-r$r"; done
echo "before: baskets at end $(count)"

echo "== deploying fix"
(cd lab && APP_DIR=../app docker compose build web publicapi > /dev/null 2>&1 && docker compose up -d web publicapi > /dev/null 2>&1)
for i in $(seq 1 60); do [ "$(curl -s -m 5 -o /dev/null -w '%{http_code}' http://localhost:5106/)" = 200 ] && break; sleep 3; done
sleep 15

echo "after: baskets at start $(count)"
for r in 1 2 3; do echo "== after r$r"; bash loadtests/battery.sh "lat-after-r$r"; done
echo "after: baskets at end $(count)"
echo DONE
