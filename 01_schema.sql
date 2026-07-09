-- =====================================================================
-- Trade Support Operations Database
-- 01_schema.sql
--
-- Purpose:
--   Models the core data an Application Production Support (APS) /
--   IT Application Support Analyst would work with day to day on a
--   trading platform: trades, their executions, the exceptions raised
--   against them, and the SLA targets used to measure support
--   performance.
--
-- Dialect: PostgreSQL (works with only minor tweaks on most RDBMS)
-- =====================================================================

DROP TABLE IF EXISTS exceptions CASCADE;
DROP TABLE IF EXISTS executions CASCADE;
DROP TABLE IF EXISTS trades CASCADE;
DROP TABLE IF EXISTS sla_targets CASCADE;
DROP TABLE IF EXISTS instruments CASCADE;
DROP TABLE IF EXISTS counterparties CASCADE;
DROP TABLE IF EXISTS traders CASCADE;

-- ---------------------------------------------------------------------
-- Reference / lookup tables
-- ---------------------------------------------------------------------

CREATE TABLE traders (
    trader_id       SERIAL PRIMARY KEY,
    trader_name     VARCHAR(100) NOT NULL,
    desk            VARCHAR(50)  NOT NULL   -- e.g. 'Rates', 'Commodities', 'Equities'
);

CREATE TABLE counterparties (
    counterparty_id   SERIAL PRIMARY KEY,
    counterparty_name VARCHAR(150) NOT NULL,
    country            VARCHAR(60),
    credit_rating      VARCHAR(10)          -- e.g. 'AA', 'BBB+'
);

CREATE TABLE instruments (
    instrument_id   SERIAL PRIMARY KEY,
    symbol          VARCHAR(20) NOT NULL,
    asset_class     VARCHAR(30) NOT NULL,   -- e.g. 'Metals', 'Power', 'FX', 'Equity'
    description     VARCHAR(150)
);

-- SLA targets: how many hours support has to resolve an exception,
-- depending on its severity and the asset class it relates to.
CREATE TABLE sla_targets (
    sla_id                  SERIAL PRIMARY KEY,
    asset_class             VARCHAR(30) NOT NULL,
    severity                VARCHAR(10) NOT NULL,   -- 'Critical', 'High', 'Medium', 'Low'
    target_resolution_hours NUMERIC(6,2) NOT NULL
);

-- ---------------------------------------------------------------------
-- Core transactional tables
-- ---------------------------------------------------------------------

CREATE TABLE trades (
    trade_id                SERIAL PRIMARY KEY,
    trade_date               DATE NOT NULL,
    instrument_id             INT NOT NULL REFERENCES instruments(instrument_id),
    counterparty_id           INT NOT NULL REFERENCES counterparties(counterparty_id),
    trader_id                 INT NOT NULL REFERENCES traders(trader_id),
    side                      VARCHAR(4) NOT NULL CHECK (side IN ('BUY','SELL')),
    quantity                  NUMERIC(18,4) NOT NULL,
    price                     NUMERIC(18,6) NOT NULL,
    status                    VARCHAR(20) NOT NULL,  -- 'BOOKED','CONFIRMED','SETTLED','CANCELLED','PENDING'
    booked_timestamp           TIMESTAMP NOT NULL,
    expected_settlement_date  DATE NOT NULL,
    actual_settlement_date    DATE                    -- NULL until settled
);

-- Executions: a trade can be filled across one or more executions
-- (useful for reconciliation queries: ordered qty vs executed qty).
CREATE TABLE executions (
    execution_id        SERIAL PRIMARY KEY,
    trade_id              INT NOT NULL REFERENCES trades(trade_id),
    execution_timestamp    TIMESTAMP NOT NULL,
    executed_quantity      NUMERIC(18,4) NOT NULL,
    executed_price         NUMERIC(18,6) NOT NULL,
    venue                  VARCHAR(50)
);

-- Exceptions: the incidents/issues a support analyst logs and works.
CREATE TABLE exceptions (
    exception_id        SERIAL PRIMARY KEY,
    trade_id               INT NOT NULL REFERENCES trades(trade_id),
    exception_type          VARCHAR(40) NOT NULL,   -- 'PRICE_BREAK','SETTLEMENT_FAIL','QTY_MISMATCH','SYSTEM_ERROR'
    severity                VARCHAR(10) NOT NULL,   -- 'Critical','High','Medium','Low'
    raised_timestamp         TIMESTAMP NOT NULL,
    resolved_timestamp       TIMESTAMP,              -- NULL while still open
    resolved_by              VARCHAR(100),
    description              VARCHAR(255)
);

-- ---------------------------------------------------------------------
-- Indexes to support the query patterns a support analyst runs most:
-- looking things up by status, by date, and by exception state.
-- ---------------------------------------------------------------------

CREATE INDEX idx_trades_status ON trades(status);
CREATE INDEX idx_trades_date ON trades(trade_date);
CREATE INDEX idx_exceptions_open ON exceptions(resolved_timestamp);
CREATE INDEX idx_exceptions_trade ON exceptions(trade_id);
CREATE INDEX idx_executions_trade ON executions(trade_id);
