# eShopOnWeb load audit

A load and performance audit of [NimblePros/eShopOnWeb](https://github.com/NimblePros/eShopOnWeb), the ASP.NET Core reference shop, run against a year of realistic data and cloud-like database latency.

**One missing index was the bottleneck.** A two-index EF Core migration, with no other code change, gave these results at 80 visitors per second (median of 3 runs):

| | Before | After |
|---|---|---|
| Add to basket, p95 | 1,996 ms | 37 ms |
| Basket page, p95 | 1,819 ms | 21 ms |
| Database CPU (of 2 cores) | 157% | 11% |
| Database reads per basket lookup | 4,559 pages | 3 pages |

Capacity went from 60–80 to 80–100 visitors per second, and the limit moved from the database to the web server.

**→ Read the full report: [REPORT.md](REPORT.md)** (findings, measurements, method and limits).

## What's in this repo

| Path | Contents |
|---|---|
| [`REPORT.md`](REPORT.md) | The audit: summary, findings, measurements, method |
| [`fix/buyerid-indexes.patch`](fix/buyerid-indexes.patch) | The fix: `Baskets.BuyerId` and `Orders.BuyerId` indexes plus the EF Core migration |
| [`lab/`](lab) | Docker Compose lab (web app, SQL Server 2022, Toxiproxy), deterministic seed and latency setup |
| [`loadtests/`](loadtests) | k6 scenario, battery and before/after scripts, result aggregation |
| [`results/`](results) | Raw k6 results for every run |
| [`notas/`](notas) | Hypotheses from the static review, written before measuring (Spanish) |

## Reproduce it

The lab builds eShopOnWeb from `./app`, which is not included here. Clone it at the audited commit:

```bash
git clone https://github.com/NimblePros/eShopOnWeb app
git -C app checkout 605beac
```

Then follow [Reproduce it](REPORT.md#reproduce-it) in the report. To measure the fix, apply the patch instead of switching branches:

```bash
git -C app apply ../fix/buyerid-indexes.patch
cd lab && docker compose up -d --build web publicapi && cd ..
bash loadtests/battery.sh after
```

## Stack

ASP.NET Core · EF Core · SQL Server 2022 · k6 · Toxiproxy · Docker Compose

---

Gaston Lucero · [LinkedIn](https://www.linkedin.com/in/gaston-skamlec-8bb339201/)
