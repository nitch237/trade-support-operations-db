-- =====================================================================
-- Trade Support Operations Database
-- 03_troubleshooting_queries.sql
--
-- Purpose:
--   The queries an Application Production Support analyst actually
--   runs day to day: finding stuck trades, reconciling executions,
--   measuring SLA breaches, spotting price anomalies, and reporting
--   incident volumes back to the business.
--
-- Each query is commented with WHY a support analyst would run it,
-- not just what it does.
-- =====================================================================


-- ---------------------------------------------------------------------
-- Query 1: Aging report — trades stuck in a non-terminal status
--
-- Why: First thing to check on a morning shift. Anything still
-- PENDING or CONFIRMED (not SETTLED/CANCELLED) that's been open more
-- than 24 hours needs investigating before it becomes a bigger problem.
-- ---------------------------------------------------------------------

SELECT
    t.trade_id,
    i.symbol,
    cp.counterparty_name,
    t.status,
    t.booked_timestamp,
    ROUND(EXTRACT(EPOCH FROM (NOW() - t.booked_timestamp)) / 3600.0, 1) AS hours_open,
    t.expected_settlement_date,
    CASE WHEN t.expected_settlement_date < CURRENT_DATE THEN 'PAST DUE' ELSE 'ON TRACK' END AS settlement_status
FROM trades t
JOIN instruments i      ON i.instrument_id = t.instrument_id
JOIN counterparties cp  ON cp.counterparty_id = t.counterparty_id
WHERE t.status NOT IN ('SETTLED', 'CANCELLED')
ORDER BY hours_open DESC;


-- ---------------------------------------------------------------------
-- Query 2: Reconciliation — booked quantity vs executed quantity
--
-- Why: A trade's booked quantity should equal the sum of its
-- executions. A mismatch usually means a partial fill wasn't followed
-- up, or a booking error — exactly the kind of thing that generates
-- a QTY_MISMATCH exception if left unchecked.
-- ---------------------------------------------------------------------

SELECT
    t.trade_id,
    i.symbol,
    t.quantity           AS booked_quantity,
    COALESCE(SUM(e.executed_quantity), 0) AS total_executed_quantity,
    t.quantity - COALESCE(SUM(e.executed_quantity), 0) AS quantity_gap
FROM trades t
JOIN instruments i ON i.instrument_id = t.instrument_id
LEFT JOIN executions e ON e.trade_id = t.trade_id
GROUP BY t.trade_id, i.symbol, t.quantity
HAVING t.quantity <> COALESCE(SUM(e.executed_quantity), 0)
ORDER BY ABS(t.quantity - COALESCE(SUM(e.executed_quantity), 0)) DESC;


-- ---------------------------------------------------------------------
-- Query 3: SLA breach analysis
--
-- Why: This is the report that goes to management. For each
-- exception, compare actual (or elapsed, if still open) resolution
-- time against the SLA target for its asset class and severity, and
-- flag anything that has breached.
-- ---------------------------------------------------------------------

WITH exception_timing AS (
    SELECT
        ex.exception_id,
        ex.trade_id,
        i.asset_class,
        ex.severity,
        ex.exception_type,
        ex.raised_timestamp,
        ex.resolved_timestamp,
        CASE
            WHEN ex.resolved_timestamp IS NOT NULL
                THEN EXTRACT(EPOCH FROM (ex.resolved_timestamp - ex.raised_timestamp)) / 3600.0
            ELSE EXTRACT(EPOCH FROM (NOW() - ex.raised_timestamp)) / 3600.0
        END AS hours_elapsed,
        CASE WHEN ex.resolved_timestamp IS NULL THEN 'OPEN' ELSE 'CLOSED' END AS exception_state
    FROM exceptions ex
    JOIN trades t       ON t.trade_id = ex.trade_id
    JOIN instruments i  ON i.instrument_id = t.instrument_id
)
SELECT
    et.exception_id,
    et.trade_id,
    et.asset_class,
    et.severity,
    et.exception_type,
    et.exception_state,
    ROUND(et.hours_elapsed, 1)              AS hours_elapsed,
    sla.target_resolution_hours,
    CASE
        WHEN et.hours_elapsed > sla.target_resolution_hours THEN 'BREACHED'
        ELSE 'WITHIN SLA'
    END AS sla_status
FROM exception_timing et
JOIN sla_targets sla
    ON sla.asset_class = et.asset_class
   AND sla.severity = et.severity
ORDER BY sla_status DESC, et.hours_elapsed DESC;


-- ---------------------------------------------------------------------
-- Query 4: Incident volume report — exceptions by asset class & severity
--
-- Why: Weekly/monthly reporting back to the business on where the
-- support burden is concentrated, so the team can prioritise fixes
-- with the core development team.
-- ---------------------------------------------------------------------

SELECT
    i.asset_class,
    ex.severity,
    COUNT(*)                                                     AS exception_count,
    COUNT(*) FILTER (WHERE ex.resolved_timestamp IS NULL)         AS still_open,
    ROUND(AVG(
        EXTRACT(EPOCH FROM (COALESCE(ex.resolved_timestamp, NOW()) - ex.raised_timestamp)) / 3600.0
    ), 1)                                                          AS avg_hours_to_resolve
FROM exceptions ex
JOIN trades t       ON t.trade_id = ex.trade_id
JOIN instruments i  ON i.instrument_id = t.instrument_id
GROUP BY i.asset_class, ex.severity
ORDER BY exception_count DESC;


-- ---------------------------------------------------------------------
-- Query 5: Counterparty risk concentration
--
-- Why: If one counterparty is generating a disproportionate share of
-- exceptions, that's worth flagging to the relationship/risk team —
-- could indicate a systemic issue on their side (e.g. confirmation
-- delays, connectivity problems).
-- ---------------------------------------------------------------------

SELECT
    cp.counterparty_name,
    COUNT(DISTINCT t.trade_id)   AS total_trades,
    COUNT(ex.exception_id)       AS total_exceptions,
    ROUND(
        COUNT(ex.exception_id)::NUMERIC / NULLIF(COUNT(DISTINCT t.trade_id), 0),
        2
    )                             AS exceptions_per_trade
FROM counterparties cp
JOIN trades t       ON t.counterparty_id = cp.counterparty_id
LEFT JOIN exceptions ex ON ex.trade_id = t.trade_id
GROUP BY cp.counterparty_name
ORDER BY exceptions_per_trade DESC;


-- ---------------------------------------------------------------------
-- Query 6: Price anomaly detection
--
-- Why: Trades priced well outside the day's typical range for that
-- instrument are a classic PRICE_BREAK trigger — often a fat-finger
-- entry or a stale market data snapshot. Uses a window function to
-- compare each trade's price against the same-day average for that
-- instrument, without a self-join.
-- ---------------------------------------------------------------------

SELECT
    trade_id,
    symbol,
    trade_date,
    price,
    daily_avg_price,
    ROUND(100.0 * (price - daily_avg_price) / daily_avg_price, 2) AS pct_deviation
FROM (
    SELECT
        t.trade_id,
        i.symbol,
        t.trade_date,
        t.price,
        AVG(t.price) OVER (PARTITION BY t.instrument_id, t.trade_date) AS daily_avg_price
    FROM trades t
    JOIN instruments i ON i.instrument_id = t.instrument_id
) priced
WHERE ABS(100.0 * (price - daily_avg_price) / daily_avg_price) > 2   -- flag >2% deviation
ORDER BY ABS(100.0 * (price - daily_avg_price) / daily_avg_price) DESC;


-- ---------------------------------------------------------------------
-- Query 7: Settlement fail report
--
-- Why: End-of-day / overnight batch check — trades that either
-- settled later than expected, or are past their expected settlement
-- date and still not settled at all. This is the kind of check that
-- feeds the "early shift resolving overnight batch issues" rota
-- mentioned in the job description.
-- ---------------------------------------------------------------------

SELECT
    t.trade_id,
    i.symbol,
    cp.counterparty_name,
    t.expected_settlement_date,
    t.actual_settlement_date,
    CASE
        WHEN t.actual_settlement_date IS NULL AND t.expected_settlement_date < CURRENT_DATE
            THEN 'FAILED - NOT SETTLED'
        WHEN t.actual_settlement_date > t.expected_settlement_date
            THEN 'SETTLED LATE'
        ELSE 'ON TIME'
    END AS settlement_outcome,
    (COALESCE(t.actual_settlement_date, CURRENT_DATE) - t.expected_settlement_date) AS days_late
FROM trades t
JOIN instruments i     ON i.instrument_id = t.instrument_id
JOIN counterparties cp ON cp.counterparty_id = t.counterparty_id
WHERE t.actual_settlement_date > t.expected_settlement_date
   OR (t.actual_settlement_date IS NULL AND t.expected_settlement_date < CURRENT_DATE)
ORDER BY days_late DESC;
