-- =====================================================================
-- Trade Support Operations Database
-- 02_seed_data.sql
--
-- Purpose:
--   Sample data. Deliberately includes the kinds of problems a
--   support analyst hunts for: stuck trades, quantity mismatches,
--   price outliers, SLA breaches, and settlement fails — so the
--   queries in 03_troubleshooting_queries.sql return real results.
-- =====================================================================

-- ---------------------------------------------------------------------
-- Reference data
-- ---------------------------------------------------------------------

INSERT INTO traders (trader_name, desk) VALUES
    ('J. Whitfield', 'Commodities'),
    ('A. Okafor',    'Commodities'),
    ('S. Meyer',     'Rates'),
    ('P. Duclos',    'FX');

INSERT INTO counterparties (counterparty_name, country, credit_rating) VALUES
    ('Meridian Bank plc',        'UK',      'AA'),
    ('Novacorp Trading SA',      'France',  'A'),
    ('Baltic Resources Ltd',     'Poland',  'BBB'),
    ('Harrow Commodities Group', 'UK',      'A+'),
    ('Solvex Energy Partners',   'Germany', 'BBB+');

INSERT INTO instruments (symbol, asset_class, description) VALUES
    ('XAU',   'Metals',      'Gold Spot'),
    ('XAG',   'Metals',      'Silver Spot'),
    ('BRENT', 'Oil',         'Brent Crude Future'),
    ('UKPWR', 'Power',       'UK Baseload Power'),
    ('NGAS',  'Natural Gas', 'European Natural Gas Future');

INSERT INTO sla_targets (asset_class, severity, target_resolution_hours) VALUES
    ('Metals',       'Critical', 2),
    ('Metals',       'High',     4),
    ('Metals',       'Medium',   8),
    ('Oil',          'Critical', 2),
    ('Oil',          'High',     4),
    ('Oil',          'Medium',   8),
    ('Power',        'Critical', 1),
    ('Power',        'High',     3),
    ('Power',        'Medium',   6),
    ('Natural Gas',  'Critical', 2),
    ('Natural Gas',  'High',     4),
    ('Natural Gas',  'Medium',   8);

-- ---------------------------------------------------------------------
-- Trades
-- Note the deliberate problem cases:
--   Trade 1  -> stuck in PENDING for a long time
--   Trade 2  -> settled late (settlement fail scenario)
--   Trade 3  -> clean, settled on time
--   Trade 4  -> price is a big outlier vs other XAU trades that day
--   Trade 5  -> qty mismatch vs its executions
--   Trade 6  -> clean
--   Trade 7  -> still PENDING, past expected settlement, no settlement yet
--   Trade 8  -> clean, settled on time
-- ---------------------------------------------------------------------

INSERT INTO trades
    (trade_date, instrument_id, counterparty_id, trader_id, side, quantity, price,
     status, booked_timestamp, expected_settlement_date, actual_settlement_date)
VALUES
    ('2026-07-01', 1, 1, 1, 'BUY',  500,  2385.50, 'PENDING',   '2026-07-01 09:14:00', '2026-07-03', NULL),
    ('2026-07-01', 3, 2, 2, 'SELL', 1000, 84.20,   'SETTLED',   '2026-07-01 10:02:00', '2026-07-03', '2026-07-05'),
    ('2026-07-01', 1, 3, 1, 'BUY',  200,  2384.90, 'SETTLED',   '2026-07-01 11:30:00', '2026-07-03', '2026-07-03'),
    ('2026-07-02', 1, 4, 1, 'BUY',  150,  2612.00, 'CONFIRMED', '2026-07-02 09:45:00', '2026-07-04', NULL),
    ('2026-07-02', 4, 5, 3, 'SELL', 800,  61.75,   'CONFIRMED', '2026-07-02 13:20:00', '2026-07-04', NULL),
    ('2026-07-02', 5, 1, 4, 'BUY',  300,  29.40,   'SETTLED',   '2026-07-02 14:05:00', '2026-07-04', '2026-07-04'),
    ('2026-06-28', 3, 2, 2, 'SELL', 600,  83.90,   'PENDING',   '2026-06-28 15:10:00', '2026-06-30', NULL),
    ('2026-07-03', 2, 3, 1, 'BUY',  1200, 30.15,   'SETTLED',   '2026-07-03 09:00:00', '2026-07-05', '2026-07-05'),
    -- Trade 9: same instrument/day as Trade 4 (XAU, 2026-07-02), priced normally,
    -- so Trade 4's 2612.00 stands out as the anomaly against this day's average.
    ('2026-07-02', 1, 2, 2, 'SELL', 250,  2388.10, 'SETTLED',   '2026-07-02 15:40:00', '2026-07-04', '2026-07-04');

-- ---------------------------------------------------------------------
-- Executions
-- Trade 5 is deliberately under-filled: ordered 800, only 650 executed.
-- ---------------------------------------------------------------------

INSERT INTO executions (trade_id, execution_timestamp, executed_quantity, executed_price, venue) VALUES
    (1, '2026-07-01 09:16:00', 500,  2385.50, 'ICE'),
    (2, '2026-07-01 10:05:00', 1000, 84.18,   'ICE'),
    (3, '2026-07-01 11:32:00', 200,  2384.90, 'LME'),
    (4, '2026-07-02 09:47:00', 150,  2612.00, 'LME'),
    (5, '2026-07-02 13:22:00', 400,  61.75,   'EEX'),
    (5, '2026-07-02 13:25:00', 250,  61.80,   'EEX'),   -- executions total 650, trade qty was 800
    (6, '2026-07-02 14:07:00', 300,  29.40,   'ICE'),
    (7, '2026-06-28 15:12:00', 600,  83.90,   'ICE'),
    (8, '2026-07-03 09:02:00', 1200, 30.15,   'ICE'),
    (9, '2026-07-02 15:42:00', 250,  2388.10, 'LME');

-- ---------------------------------------------------------------------
-- Exceptions
-- Mix of open/closed, and some deliberately breaching their SLA target.
-- ---------------------------------------------------------------------

INSERT INTO exceptions
    (trade_id, exception_type, severity, raised_timestamp, resolved_timestamp, resolved_by, description)
VALUES
    -- Trade 1: still open, critical, raised well outside its 2h SLA target
    (1, 'SETTLEMENT_FAIL', 'Critical', '2026-07-03 08:00:00', NULL, NULL,
        'Trade still PENDING two days past expected settlement date'),

    -- Trade 2: closed, but took 30h against a 4h High target -> breached
    (2, 'SETTLEMENT_FAIL', 'High', '2026-07-03 09:00:00', '2026-07-04 15:00:00', 'M. Nitcheu Moukam',
        'Settlement delayed by counterparty confirmation issue'),

    -- Trade 4: price break, resolved within SLA
    (4, 'PRICE_BREAK', 'High', '2026-07-02 10:00:00', '2026-07-02 12:30:00', 'M. Nitcheu Moukam',
        'Executed price outside expected tolerance vs market data snapshot'),

    -- Trade 5: quantity mismatch, still open
    (5, 'QTY_MISMATCH', 'Medium', '2026-07-02 16:00:00', NULL, NULL,
        'Executed quantity does not match booked trade quantity'),

    -- Trade 7: critical, still open, raised well outside its 1h Power SLA
    (7, 'SETTLEMENT_FAIL', 'Critical', '2026-06-30 09:00:00', NULL, NULL,
        'Trade still PENDING past expected settlement date'),

    -- Trade 3: minor, resolved comfortably within SLA
    (3, 'SYSTEM_ERROR', 'Low', '2026-07-01 12:00:00', '2026-07-01 13:00:00', 'M. Nitcheu Moukam',
        'Duplicate confirmation message from downstream feed, no impact');
