# Wine Inventory & Replenishment Pipeline — Montgomery County ABS

> **Status:** The pipeline and data model are built, and all six hypotheses are tested.

## Executive summary (30 seconds)

Montgomery County's alcohol business (ABS) sells 43% less wine in its stores than in 2019, while its
fall wine buying ran ahead of sales. Meanwhile, **55% of wine stock would take over 3 months to sell**,
worth $7.2M at retail, and some top sellers have run out.
**Recommendation:** hold January orders on 343 slow wines, starting with the 105 that were also
over-bought, and use that money to restock the top sellers that are out.
*Inventory as of late December 2026.*

**[See the full dashboard (PDF)](docs/MarylandWineDashboard.pdf)**

**What this project demonstrates:** Python API extraction (Socrata) · scheduled GitHub Actions pipeline ·
Postgres (Supabase) · dbt staging/intermediate/marts, SCD2 snapshots, incremental models, tests and source
freshness · star-schema modeling · Power BI with row-level security · a documented data-quality log.

## The business question

Montgomery County, MD runs its own alcohol wholesale and retail business, Alcohol Beverage Services (ABS).
It supplies licensed bars, restaurants and shops, and runs its own retail stores. Holiday orders go out in
October–November. **Which wine items should ABS reorder, hold or cut, and where is inventory out of line with demand?**

### Hypotheses (tested, not assumed)

| # | Hypothesis | Result |
|---|---|---|
| H1 | Store wine sales fell while licensee sales held up better | **Supported.** Stores −43%, licensees −16% (summer 2019 vs 2026) |
| H2 | Inventory is out of line with sales | **Supported.** 55% of stock is in wines with over 3 months of supply |
| H3 | Transfers to stores aren't keeping up with sales | **Not supported.** Stores received 1.12 cases per case sold in summer 2026 |
| H4 | Wine supply is concentrated in a few suppliers | **Not supported.** HHI 908. Gallo did grow from 17% to 25% of store wine, mostly through bought brands |
| H5 | The store decline comes from carrying fewer wines | **Not supported.** 87% of the drop is the same wines selling less |
| H6 | Purchase orders follow demand | **Supported, with exceptions.** Correlation 0.84, but 171 wines were bought at 1.9× their November sales |

## Architecture

```mermaid
flowchart LR
    A[Montgomery County<br/>Socrata API<br/>3 datasets] -->|Python extract<br/>paging, retries, app token| B[landing/<br/>dated .csv.gz files<br/>committed to git]
    B -->|load.py<br/>COPY, idempotent| C[(Supabase Postgres<br/>raw schema)]
    C -->|dbt| D[staging<br/>typed + cleaned]
    D --> E[intermediate]
    E --> F[marts<br/>star schema]
    E --> G[snapshots<br/>SCD2 item history]
    F --> H[Power BI<br/>RLS by category]
    S[GitHub Actions<br/>daily 14:37 UTC] -.runs.-> A
    S -.runs.-> C
    S -.dbt build + tests + freshness.-> F
```

| Layer | Tool | Notes |
|---|---|---|
| Extract | Python (`requests`) | `extract/extract.py`. Skips datasets the county hasn't changed (`rowsUpdatedAt`) |
| Landing | gzipped CSV in git | Inventory and purchases are overwritten upstream, so these files are the only history |
| Storage | Postgres on Supabase | `raw` schema, all text, one transaction per file |
| Transform | dbt | `staging` → `intermediate` → `marts`, plus `snapshots` |
| Quality | dbt tests, source freshness | 75+ tests; the job fails if inventory is >2 days stale |
| Present | Power BI | Connects to `marts` only |

Data model: [docs/erd.md](docs/erd.md)

### Pipeline reliability: fixing a timeout

Two dbt models began timing out after the pipeline grew. Tables are rebuilt daily, and Postgres had
no planner statistics for the new ones, so it chose slow query plans. I added an `ANALYZE` step after
each table is built. In a test on 342,000 rows, one model went from over 60 seconds to under 1 second.

### Row-level security

Managers only see their own category. One dynamic role matches the signed-in user's email to an access
table (`rls_category_access`), so adding a user means adding a row, not a new role. Access is by category
because the county's data has no store column. The emails are examples.

The same table, viewed as two different managers:

![Viewed as the wine manager: only wine sales are visible](docs/images/rls-wine-manager.png)

![Viewed as the beer manager: only beer and keg sales are visible](docs/images/rls-beer-manager.png)

**Limit:** Power BI enforces this for viewers of a published report. Anyone who opens the `.pbix` file
directly can see all the data, which is public.

## Data sources

| Dataset | Socrata ID | Upstream behavior | Grain | Units |
|---|---|---|---|---|
| Warehouse and Retail Sales | `v76h-r7br` | Appended monthly | item × month | cases (documented) |
| Product Purchases by DLC | `kpfd-c5d5` | **Overwritten** monthly (last month only) | PO line | cases (documented) |
| ABS Store Inventory and Sale Items | `ib5t-5ncy` | **Overwritten** daily | item (county total) | bottles (inferred, log #7) |

## Data-quality log

22 issues logged so far. Full table with detection method and decision: [docs/data_quality_log.md](docs/data_quality_log.md).
Highlights:
- Inventory and purchases are overwritten upstream. History exists only because this pipeline saves it daily.
- 5,941 item codes changed supplier or description over time. Handled with an SCD2 snapshot and supplier-at-time on facts.
- Sales history has a 5½-year gap (Oct 2020–May 2026). Not imputed; comparisons use matched months.

## Findings

### H1 — Did store wine sales fall while licensee sales held up better? **Supported.**

![Dashboard page: store wine sales fell from 84.1K to 47.9K cases, down 43%](docs/images/h1-store-sales.png)

*December 23, 2026 snapshot. The first card shows 13; it was 15 on December 22.*

- Wine sales in county stores fell **43%**, from 84,100 cases in summer 2019 to 47,900 in summer 2026.
- Licensee sales (restaurants and private shops) fell 16%, from 141,400 cases to 118,900.

**Limit:** this compares two summers (June–August), so it doesn't show when the drop happened.
There's no sales data at all from October 2020 to May 2026.

### H2 — Is inventory out of line with sales? **Supported.**

![Dashboard page: 55% of warehouse wine would take over 3 months to sell](docs/images/h2-months-of-supply.png)

*December 23, 2026 snapshot.*

- Overall supply looks healthy at 2.1 months, but it's unevenly spread. **55% of the cases on hand are in
  343 wines that would take over 3 months to sell**, or aren't moving at all.
- That slow stock is worth $7.2M at retail, and 105 of those wines were also bought well over their sales.
- At the other end, 83 wines had under 2 weeks of supply left.

**Limits:** $7.2M is retail value, not what ABS paid. It's also a late-December snapshot, so holiday sales will
clear some of this stock. Supply is measured against September and November 2026, because October is missing.

### H3 — Are transfers to stores failing to keep up with sales? **Not supported.**

![Dashboard page: stores received 1.12 cases per case sold in summer 2026](docs/images/h3-transfers.png)

- Stores received **1.12 cases for every case sold** in summer 2026, up from 0.99 in summer 2019.
- The surplus came mostly from June and July, when stores received about 5,500 more cases than they sold.
- It was temporary: the ratio was back to 1.03 in August and 0.96 in September.

**Limit:** the cause of the June–July surplus is unknown.

### H4 — Is wine supply concentrated in a few suppliers? **Not supported.**

![Dashboard page: Gallo supplies 25% of store wine, up from 17% in 2019](docs/images/h4-suppliers.png)

- Store wine sales are spread across about 150 suppliers. The concentration score (HHI) is **908**,
  up from 713 in 2019. The [US Justice Department](https://www.justice.gov/atr/herfindahl-hirschman-index)
  generally treats 1,000–1,800 as moderately concentrated, so 908 falls below that range.
- E & J Gallo did grow, from 17% to 25% of store wine.
- **About 80% of that rise came from former Constellation brands**, which are now listed under Gallo.
  Wines already listed under Gallo before 2021 slipped from 16.7% to 14.3% of store wine.

### H5 — Does the store decline come from carrying fewer wines? **Not supported.**

![Dashboard page: the same wines sell 46% less in stores and 22% less at licensees](docs/images/h5-same-wines.png)

- **87% of the drop came from the same wines selling less.** Only 13% came from changes in the range.
- The 1,408 wines sold in stores both summers fell 46% there, but only 22% at licensees.
- The top 500 of those wines account for 93% of the cases they lost.

**Limits:** this shows where sales were lost, not why shoppers bought less. Licensees include restaurants,
so they aren't a direct match for a store.

### H6 — Do purchase orders follow demand? **Supported, but amounts are off for some wines.**

![Dashboard page: 171 wines were bought at 1.9 times their November sales](docs/images/h6-purchase-orders.png)

*December 23, 2026 snapshot.*

- Wines that sell more are bought more: rank correlation **0.84** across 6,028 wines
  (orders Sep–Nov 2026 vs store and licensee sales, Jun–Aug 2026).
- **171 wines were bought at 1.9× their November sales**, about 24,000 extra cases over three months.
- 100 wines were bought well under their sales, but 78 of them still had stock.
  **Six had run out of warehouse stock as of December 23, 2026**, led by Yellow Tail Merlot 1.5L.

**Not answered yet:** whether the extra buying was holiday stock. December 2026 sales weren't available,
and only three months of orders exist.

## Recommendations

1. **Hold January orders on the 343 wines with over 3 months of stock**, starting with the 105 that
   were also over-bought. Getting them down to 3 months means about 17,000 fewer cases.
2. **Restock the class A wines that have run out**, starting with Yellow Tail Merlot 1.5L
   (15 class A wines out of warehouse stock for 7 or more days, as of Dec 22, 2026).
   Confirm first that none were discontinued.
3. **Compare prices, shelf space and stock with private shops for the top 500 wines.** The same wines
   fell 46% in county stores but only 22% at licensees.

## Limitations

- **Inventory history:** the daily pull started on November 16, 2026. On that date
  there were 0 days of inventory history, plus 1 backfilled manual export (2026-10-08). By late December
  there were about five weeks of daily snapshots, so inventory trends are limited to that window.
- **Purchases history:** one month at a time upstream. History = months collected since launch, plus 1 backfilled month (Sep 2026).
- **No store-level inventory:** Inventory is one total per wine with no store breakdown. It appears to count warehouse
  stock in whole cases, which is inferred from the numbers and not documented by the county.
- **Sales gap:** no data Oct 2020–May 2026 (plus earlier missing months), so no trend can be drawn across it.
  October 2026 is also missing, so "recent sales" means September and November 2026.
- **No cost or margin:** prices are retail prices only, so inventory value is stated at retail.

## Repository layout

```
.github/workflows/daily_pipeline.yml   scheduled job
extract/        Socrata client, extract, load, CSV backfill
landing/        dated raw files (inventory, purchases); sales is re-pullable and not committed
dbt/            models/{staging,intermediate,marts}, snapshots, seeds, tests
data/manual_exports/  original CSVs downloaded by hand from the county portal (kept as-is)
powerbi/        MarylandDashboard.pbix and RLS notes
docs/           dashboard PDF and images, SETUP.md, data_quality_log.md, erd.md
```

## Run it

Step-by-step setup (GitHub Actions, Supabase, local runs): [docs/SETUP.md](docs/SETUP.md)
