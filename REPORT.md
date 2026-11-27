# Load audit: eShopOnWeb

**Public sample audit by Gaston Lucero** · November 2026
Application: [NimblePros/eShopOnWeb](https://github.com/NimblePros/eShopOnWeb) at commit `605beac` (ASP.NET Core 11, EF Core, SQL Server)

## Summary

eShopOnWeb is the well known ASP.NET Core reference shop. With a year's worth of realistic data and cloud like database latency, it holds **between 60 and 80 visitors per second**. Past that point the database CPU saturates and adding a product to the basket goes from about 70 ms to about 2 seconds (p95).

The cause is one missing index. Every lookup of a basket by its buyer scans the whole `Baskets` table, and that table only grows, because abandoned anonymous baskets are never removed. The lookup runs on every page a shopper with a basket sees, not only on the basket page.

A two index migration, with no other code change, gave these results (median of 3 runs, 2 ms database round trip):

| At 80 visitors per second | Before | After |
|---|---|---|
| Add to basket, p95 | 1,996 ms | 37 ms |
| Basket page, p95 | 1,819 ms | 21 ms |
| Database CPU (of 2 cores) | 157% | 11% |
| Database reads per basket lookup | 4,559 pages | 3 pages |

The database stops being the bottleneck: at the same load it uses about 14 times less CPU. The ceiling moves from **between 60 and 80** to **between 80 and 100 visitors per second**, and the new limit is the web server's CPU. Without simulated latency the same fix took the ceiling from 60 to 120 visitors per second.

## Findings

| # | Finding | Evidence | Fix | Effort |
|---|---|---|---|---|
| F1 | No index on `Baskets.BuyerId` | 4,559 logical reads and 19 ms CPU per lookup; database CPU at 157% at 80 visitors/s | `HasIndex(b => b.BuyerId)` plus migration | XS |
| F2 | No index on `Orders.BuyerId` | Same pattern in "My orders" (by code review; not load tested) | Same migration | XS |
| F3 | Catalog paging without `ORDER BY` | EF Core logs warning 10102 at runtime; pages are not deterministic | `OrderBy(i => i.Id)` in `CatalogFilterPaginatedSpecification` | XS |
| F4 | Abandoned anonymous baskets are never removed | About 400,000 basket rows in the test data, growing with every visitor who opens the basket | Scheduled cleanup of anonymous baskets older than N days | S |
| F5 | After F1, the web tier is the limit | Web CPU at 180% to 200% of its 2 cores from 100 visitors/s, database at 11% | Profile the web process before adding instances | M |

### F1. Missing index on `Baskets.BuyerId` (fixed and measured)

`BasketQueryService.CountTotalBasketItems` and `BasketViewModelService.GetOrCreateBasketForUser` both filter `Baskets` by `BuyerId`. The first is called from the basket badge in the shared layout, so it runs on **every page** viewed by a signed in user or by an anonymous visitor who has a basket cookie.

The EF Core model indexes `BasketItems.BasketId`, `Catalog.CatalogBrandId`, `Catalog.CatalogTypeId` and `OrderItems.OrderId`, but not `Baskets.BuyerId`. SQL Server has to scan the whole table on each lookup.

Query evidence (same shape as `CountTotalBasketItems`, about 400,000 baskets):

```
Before: Table 'Baskets'. Scan count 1, logical reads 4559   CPU time = 19 ms
After:  Table 'Baskets'. Scan count 1, logical reads 3      CPU time = 0 ms
```

The fix is in branch `perf/buyerid-indexes`: `HasIndex` in `BasketConfiguration` and `OrderConfiguration`, migration `20261124120000_AddBuyerIdIndexes` and the updated model snapshot. The app applies it on startup.

### F2. Missing index on `Orders.BuyerId`

"My orders" filters `Orders` by `BuyerId`, with the same problem as F1. The index is in the same migration. This flow was not part of the load test, so there is no measured impact for it.

### F3. Catalog paging without `ORDER BY`

`CatalogFilterPaginatedSpecification` uses `Skip` and `Take` without `OrderBy`. EF Core itself logs a warning at runtime. Without an order, SQL Server may return rows in any order, so a product can show up on two pages or on none. This is a correctness bug more than a performance one.

### F4. Anonymous baskets grow forever

Each anonymous visitor who opens the basket creates a `Basket` row, and nothing deletes them. With F1 fixed the lookup cost no longer depends on table size, but storage, index maintenance and backups still do. A scheduled job that removes anonymous baskets older than, for example, 30 days keeps the table bounded.

### F5. The web tier is the next limit

After F1 the database sits at about 11% CPU while the web container reaches 180% to 200% of its 2 cores at 100 visitors per second. The next step would profile the web process (Razor rendering, antiforgery and cookie handling, logging) to see whether that ceiling can rise before paying for more instances.

## Measurements

Each iteration is a new anonymous visitor: open a random catalog page, and 30% of the time add a product to the basket and view the basket. Load is a constant arrival rate for 60 seconds per level. The database round trip has 2 ms of simulated latency.

Values are the **median of 3 runs**, with the range of the 3 runs in brackets. Times are p95.

**Before the fix**

| Visitors/s | Add to basket | Basket page | DB CPU | Web CPU | Notes |
|---|---|---|---|---|---|
| 20 | 49 ms [47 to 50] | 56 ms [56 to 58] | 39% | 34% | |
| 40 | 50 ms [48 to 80] | 59 ms [56 to 71] | 78% | 64% | |
| 60 | 69 ms [65 to 77] | 81 ms [79 to 90] | 114% | 94% | stable |
| 80 | 1,996 ms [309 to 11,989] | 1,819 ms [307 to 9,795] | 157% | 145% | degraded in all 3 runs |
| 120 | 14,506 ms | 12,097 ms | 136% | 157% | k6 could only reach 56/s |

**After the fix**

| Visitors/s | Add to basket | Basket page | DB CPU | Web CPU | Notes |
|---|---|---|---|---|---|
| 20 | 26 ms [26 to 27] | 12 ms [12 to 13] | 3% | 32% | |
| 40 | 26 ms [26 to 27] | 12 ms [12 to 13] | 6% | 58% | |
| 60 | 30 ms [29 to 30] | 15 ms [14 to 16] | 8% | 86% | |
| 80 | 37 ms [36 to 40] | 21 ms [20 to 22] | 11% | 115% | stable |
| 100 | 8,291 ms [4,241 to 8,493] | 6,464 ms [3,361 to 6,514] | 11% | 182% | web CPU saturated |
| 120 | 7,266 ms [6,067 to 15,704] | 5,554 ms [3,394 to 11,631] | 15% | 184% | web CPU saturated |

CPU percentages are of one core; each container has 2 cores, so 200% is the ceiling. No request failed in any run: past the limit the app queues work and gets slow instead of returning errors.

The catalog home page is served from an in memory cache, so its latency barely moves until the web server's CPU saturates.

**Without simulated latency (one run per level).** The first exploratory runs had no added latency. There the fix took the ceiling from 60 to 120 visitors per second (add to basket p95 at 80/s: 760 ms before, 13 ms after). The runs above, with latency, are the ones to trust: they are closer to a cloud deployment and repeated three times.

## Method and environment

- **Lab:** Docker Compose on a 16 core Windows workstation. Web app capped at 2 CPUs and 2 GB, SQL Server 2022 capped at 2 CPUs and 4 GB. Database traffic goes through Toxiproxy with 1 ms of latency each way (`lab/latency.sh`), like an app and database in the same cloud region.
- **Data:** 20,012 products, about 400,000 baskets with 300,000 lines, and 100,000 orders with 250,000 lines (`lab/seed.sql`, deterministic). The test itself adds baskets: 416,000 when the before runs started and 430,000 when the after runs started, so the fixed app was measured against a slightly larger table.
- **Load:** k6 with constant arrival rate (`loadtests/shop.js`, `loadtests/battery.sh`), 3 repetitions per state (`loadtests/before-after.sh`), aggregated with `loadtests/aggregate.js`.
- **Limits:** absolute numbers depend on hardware; the before and after comparison is what matters. k6 ran on the same machine as the lab, outside the containers' CPU limits.

## Reproduce it

```bash
cd lab
docker compose up -d --build      # builds eShopOnWeb from ../app
# wait until http://localhost:5106 answers, then load the data and the latency:
docker compose cp seed.sql sqlserver:/tmp/seed.sql
docker compose exec sqlserver /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -P '@someThingComplicated1234' -C -i /tmp/seed.sql
bash latency.sh
cd ..
bash loadtests/battery.sh before
```

To measure the fix, check out branch `perf/buyerid-indexes` in `app`, rebuild with `docker compose up -d --build web publicapi`, and run `bash loadtests/battery.sh after`.
