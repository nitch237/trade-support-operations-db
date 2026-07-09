# Trade Support Operations Database

A SQL portfolio project modelling the day-to-day work of an **Application Production Support (APS) / IT Application Support Analyst** on a trading platform — trade lifecycle, exception tracking, and SLA breach analysis.

## Why this project

Production support roles in electronic/front-office trading aren't about writing new features — they're about **keeping the platform healthy and answering "what went wrong and why"** fast. This project is built around that lens: every query here is something a support analyst genuinely runs, not a generic textbook exercise.

## Schema overview

```
traders ──┐
          │
counterparties ──┐
                  │
instruments ──┬── trades ──┬── executions
              │            │
              └── sla_targets   └── exceptions
```

- **trades** — the core trade lifecycle record: booked, confirmed, settled, pending, or cancelled.
- **executions** — one or more fills per trade; used to reconcile ordered vs. executed quantity.
- **exceptions** — incidents raised against a trade (price breaks, settlement fails, quantity mismatches, system errors), with open/closed state.
- **sla_targets** — resolution-time targets by asset class and severity, used to measure SLA performance.

## The queries — and what each one demonstrates

| # | Query | Real-world purpose |
|---|-------|---------------------|
| 1 | **Aging report** | Morning-shift check: what's stuck in a non-terminal status and how long has it been open. |
| 2 | **Reconciliation** | Booked quantity vs. executed quantity — catches partial fills that were never followed up. |
| 3 | **SLA breach analysis** | Compares actual (or elapsed, if still open) resolution time against target, and flags breaches. |
| 4 | **Incident volume report** | Weekly/monthly reporting: where is the support burden concentrated, by asset class and severity. |
| 5 | **Counterparty risk concentration** | Flags counterparties generating a disproportionate share of exceptions relative to their trade volume. |
| 6 | **Price anomaly detection** | Window-function based outlier detection — trades priced well outside the day's typical range for that instrument. |
| 7 | **Settlement fail report** | End-of-day / overnight batch check for late or failed settlements. |

Each query file is commented with **why** an analyst would run it, not just what it does — that's deliberate, since in an interview you want to narrate the business reasoning, not just the SQL syntax.

## Files

- `01_schema.sql` — DDL: tables, constraints, indexes.
- `02_seed_data.sql` — realistic sample data with the problem cases (stuck trades, a quantity mismatch, a price outlier, SLA breaches, a settlement fail) deliberately built in.
- `03_troubleshooting_queries.sql` — the seven analysis queries.

## How to run it

Written for **PostgreSQL**. To try it locally:

```bash
createdb trade_support_db
psql trade_support_db -f 01_schema.sql
psql trade_support_db -f 02_seed_data.sql
psql trade_support_db -f 03_troubleshooting_queries.sql
```

(The logic has also been validated against SQLite during development — see `test/` — so it will run on most mainstream RDBMS with only minor syntax adjustments, e.g. `SERIAL` → `AUTOINCREMENT`, `EXTRACT(EPOCH FROM ...)` → `julianday(...)`.)

## Talking points for interview

- **Query 3 (SLA breach)** is the one to lead with — it's the report that actually gets shown to management, and it shows you can join reference data (SLA targets) against transactional data to produce a governance metric, not just retrieve rows.
- **Query 6 (price anomaly)** shows window function usage (`AVG() OVER (PARTITION BY ...)`) without a self-join — a step up from basic `GROUP BY` and a good one to mention if asked "what's the most advanced SQL you've written."
- **Query 2 and 7** map directly onto the "first-line support rota... early shift for resolving overnight batch issues" language in the CIT Business Support JD — you can literally say "this is the kind of check I'd run at the start of that shift."
