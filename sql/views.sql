-- =====================================================================
-- Booking Ledger - views.sql (reporting views and star-schema data mart)
-- Project: Booking Ledger (educational prototype)
-- Load after schema.sql and seed.sql. Portable: PostgreSQL, MySQL 8,
-- MariaDB, SQLite. Requirement R16.
-- Reports assume valid committed booking, accounting and night-claim data.
-- The views do not validate or repair invalid input; T23 detects missing
-- active claims for completed stays, which can otherwise distort occupancy.
--
-- Reconciliation rule (why the numbers cannot be inflated by joins):
--   All lines of one ledger event sum to zero by design, so a total of
--   "all lines" is always 0 and means nothing. Every reported amount is
--   therefore defined by ACCOUNT KIND (and, where needed, EVENT KIND):
--     guest_charged     =  platform_cash lines of charge events
--     guest_refunded    = -platform_cash lines of refund events
--     host_paid_out     = -platform_cash lines of payout events
--     host_recovered    =  platform_cash lines of recovery events
--     host_entitlement  = -(host_payable + host_receivable) lines of
--                         charge, host_fee and refund events
--     host_payable_open = -host_payable lines of all events
--     host_receivable_open = host_receivable lines of all events
--     fee_revenue       = -fee_revenue lines of all events
--     platform_cash     =  platform_cash lines of all events
--   Each amount is aggregated to booking grain in its own step BEFORE it
--   is joined to anything else. Joining payout rows to refund rows first
--   would repeat the payout once per refund (2 x 194 = 388).
-- =====================================================================

DROP VIEW IF EXISTS mart_fact_ledger_line;
DROP VIEW IF EXISTS mart_fact_night;
DROP VIEW IF EXISTS mart_dim_guest;
DROP VIEW IF EXISTS mart_dim_listing;
DROP VIEW IF EXISTS mart_dim_date;
DROP VIEW IF EXISTS v_occupancy;
DROP VIEW IF EXISTS v_refund_reconciliation;
DROP VIEW IF EXISTS v_platform_fee_revenue;
DROP VIEW IF EXISTS v_host_income;
DROP VIEW IF EXISTS v_booking_settlement;

-- ---------------------------------------------------------------------
-- V1. v_booking_settlement: one row per booking, every amount derived
--     from signed ledger lines by account kind (see rule above).
-- ---------------------------------------------------------------------
CREATE VIEW v_booking_settlement AS
WITH line AS (
    SELECT t.booking_id, t.kind AS event_kind, a.account_kind, e.signed_cents
    FROM ledger_entry e
    JOIN ledger_txn t     ON t.txn_id = e.txn_id
    JOIN ledger_account a ON a.account_id = e.account_id
),
per_booking AS (
    SELECT booking_id,
        SUM(CASE WHEN account_kind = 'platform_cash' AND event_kind = 'charge'
                 THEN signed_cents ELSE 0 END)                       AS guest_charged_cents,
       -SUM(CASE WHEN account_kind = 'platform_cash' AND event_kind = 'refund'
                 THEN signed_cents ELSE 0 END)                       AS guest_refunded_cents,
       -SUM(CASE WHEN account_kind = 'platform_cash' AND event_kind = 'payout'
                 THEN signed_cents ELSE 0 END)                       AS host_paid_out_cents,
        SUM(CASE WHEN account_kind = 'platform_cash' AND event_kind = 'recovery'
                 THEN signed_cents ELSE 0 END)                       AS host_recovered_cents,
       -SUM(CASE WHEN account_kind IN ('host_payable', 'host_receivable')
                  AND event_kind IN ('charge', 'host_fee', 'refund')
                 THEN signed_cents ELSE 0 END)                       AS host_entitlement_cents,
       -SUM(CASE WHEN account_kind = 'host_payable'
                 THEN signed_cents ELSE 0 END)                       AS host_payable_open_cents,
        SUM(CASE WHEN account_kind = 'host_receivable'
                 THEN signed_cents ELSE 0 END)                       AS host_receivable_open_cents,
       -SUM(CASE WHEN account_kind = 'fee_revenue'
                 THEN signed_cents ELSE 0 END)                       AS fee_revenue_cents,
        SUM(CASE WHEN account_kind = 'platform_cash'
                 THEN signed_cents ELSE 0 END)                       AS platform_cash_cents
    FROM line
    GROUP BY booking_id
)
SELECT b.booking_id, b.listing_id, l.host_id, b.state,
       p.guest_charged_cents, p.guest_refunded_cents,
       p.guest_charged_cents - p.guest_refunded_cents AS guest_net_paid_cents,
       p.host_entitlement_cents, p.host_paid_out_cents, p.host_recovered_cents,
       p.host_payable_open_cents, p.host_receivable_open_cents,
       p.fee_revenue_cents, p.platform_cash_cents
FROM booking b
JOIN listing l      ON l.listing_id = b.listing_id
JOIN per_booking p  ON p.booking_id = b.booking_id;

-- ---------------------------------------------------------------------
-- V2. v_host_income: what each host has earned, received and still owes.
-- ---------------------------------------------------------------------
CREATE VIEW v_host_income AS
SELECT s.host_id,
       u.display_name                    AS host_name,
       COUNT(*)                          AS bookings,
       SUM(s.host_entitlement_cents)     AS entitlement_cents,
       SUM(s.host_paid_out_cents)        AS paid_out_cents,
       SUM(s.host_recovered_cents)       AS recovered_cents,
       SUM(s.host_payable_open_cents)    AS payable_open_cents,
       SUM(s.host_receivable_open_cents) AS receivable_open_cents
FROM v_booking_settlement s
JOIN app_user u ON u.user_id = s.host_id
GROUP BY s.host_id, u.display_name;

-- ---------------------------------------------------------------------
-- V3. v_platform_fee_revenue: platform fee revenue per posting month,
--     split into guest fees, host fees and refund reversals.
-- ---------------------------------------------------------------------
CREATE VIEW v_platform_fee_revenue AS
SELECT SUBSTR(CAST(t.posted_at AS CHAR(19)), 1, 7) AS posted_month,
      -SUM(CASE WHEN t.kind = 'charge'   THEN e.signed_cents ELSE 0 END) AS guest_fee_cents,
      -SUM(CASE WHEN t.kind = 'host_fee' THEN e.signed_cents ELSE 0 END) AS host_fee_cents,
      -SUM(CASE WHEN t.kind = 'refund'   THEN e.signed_cents ELSE 0 END) AS refund_reversal_cents,
      -SUM(e.signed_cents)                                                AS net_fee_revenue_cents
FROM ledger_entry e
JOIN ledger_txn t     ON t.txn_id = e.txn_id
JOIN ledger_account a ON a.account_id = e.account_id
WHERE a.account_kind = 'fee_revenue'
GROUP BY SUBSTR(CAST(t.posted_at AS CHAR(19)), 1, 7);

-- ---------------------------------------------------------------------
-- V4. v_refund_reconciliation: processor records (payment, payout)
--     against the ledger for every refunded booking. Each source is
--     aggregated per booking first, so two refunds still show ONE payout.
-- ---------------------------------------------------------------------
CREATE VIEW v_refund_reconciliation AS
WITH charged AS (
    SELECT booking_id, SUM(amount_cents) AS charged_cents
    FROM payment WHERE charge_txn_id IS NULL GROUP BY booking_id
),
refunded AS (
    SELECT booking_id, COUNT(*) AS refund_count, SUM(amount_cents) AS refunded_cents
    FROM payment WHERE charge_txn_id IS NOT NULL GROUP BY booking_id
),
paid AS (
    SELECT booking_id, COUNT(*) AS payout_count, SUM(amount_cents) AS paid_out_cents
    FROM payout GROUP BY booking_id
)
SELECT r.booking_id,
       c.charged_cents,
       r.refund_count,
       r.refunded_cents,
       COALESCE(p.payout_count, 0)   AS payout_count,
       COALESCE(p.paid_out_cents, 0) AS paid_out_cents,
       s.host_entitlement_cents,
       s.host_receivable_open_cents,
       s.fee_revenue_cents,
       s.platform_cash_cents,
       CASE WHEN c.charged_cents = s.guest_charged_cents
             AND r.refunded_cents = s.guest_refunded_cents
             AND COALESCE(p.paid_out_cents, 0) = s.host_paid_out_cents
            THEN 'matched' ELSE 'MISMATCH' END AS ledger_check
FROM refunded r
JOIN charged c              ON c.booking_id = r.booking_id
JOIN v_booking_settlement s ON s.booking_id = r.booking_id
LEFT JOIN paid p            ON p.booking_id = r.booking_id;

-- ---------------------------------------------------------------------
-- V5. v_occupancy: per listing and month, occupied nights of completed
--     stays over DISTINCT offered dates (two plans on one night count once).
-- ---------------------------------------------------------------------
CREATE VIEW v_occupancy AS
WITH offered AS (
    SELECT listing_id, SUBSTR(CAST(stay_date AS CHAR(10)), 1, 7) AS stay_month,
           COUNT(DISTINCT stay_date) AS offered_nights
    FROM nightly_offer
    GROUP BY listing_id, SUBSTR(CAST(stay_date AS CHAR(10)), 1, 7)
),
occupied AS (
    SELECT n.listing_id, SUBSTR(CAST(n.stay_date AS CHAR(10)), 1, 7) AS stay_month,
           COUNT(*) AS occupied_nights
    FROM booked_night n
    JOIN booking b ON b.booking_id = n.booking_id
    WHERE b.state = 'completed'
    GROUP BY n.listing_id, SUBSTR(CAST(n.stay_date AS CHAR(10)), 1, 7)
)
SELECT o.listing_id, o.stay_month, o.offered_nights,
       COALESCE(x.occupied_nights, 0) AS occupied_nights,
       ROUND(100.0 * COALESCE(x.occupied_nights, 0) / o.offered_nights, 1) AS occupancy_pct
FROM offered o
LEFT JOIN occupied x ON x.listing_id = o.listing_id AND x.stay_month = o.stay_month;

-- =====================================================================
-- Star-schema data mart (dimensional views over the normalised core).
--   Facts: mart_fact_night (grain: one booked night)
--          mart_fact_ledger_line (grain: one signed ledger line)
--   Dimensions: mart_dim_date, mart_dim_listing, mart_dim_guest
-- =====================================================================

CREATE VIEW mart_dim_date AS
SELECT stay_date                                   AS date_key,
       SUBSTR(CAST(stay_date AS CHAR(10)), 1, 4)   AS year_number,
       SUBSTR(CAST(stay_date AS CHAR(10)), 1, 7)   AS month_key,
       holiday_name,
       CASE WHEN holiday_name IS NULL THEN 0 ELSE 1 END AS is_holiday
FROM calendar_day;

-- The location hierarchy has a fixed depth (city > region > country),
-- so the dimension flattens it with two self-joins.
CREATE VIEW mart_dim_listing AS
SELECT l.listing_id, l.title, l.unit_kind, l.capacity, l.state AS listing_state,
       l.host_id, u.display_name AS host_name,
       city.name AS city, region.name AS region, country.name AS country
FROM listing l
JOIN app_user u        ON u.user_id = l.host_id
JOIN location city     ON city.location_id = l.location_id
JOIN location region   ON region.location_id = city.parent_id
JOIN location country  ON country.location_id = region.parent_id;

CREATE VIEW mart_dim_guest AS
SELECT g.user_id AS guest_id, u.display_name AS guest_name, g.home_country
FROM guest_profile g
JOIN app_user u ON u.user_id = g.user_id;

CREATE VIEW mart_fact_night AS
SELECT n.booking_id, n.stay_date AS date_key, n.listing_id, b.guest_id, n.plan_id,
       b.state AS booking_state,
       n.agreed_cents,
       ROUND(CAST(n.agreed_cents AS DECIMAL(18,0)) * f.guest_bps / 10000.0, 0) AS guest_fee_cents,
       ROUND(CAST(n.agreed_cents AS DECIMAL(18,0)) * f.host_bps / 10000.0, 0)  AS host_fee_cents,
       CASE WHEN b.state = 'completed' THEN 1 ELSE 0 END AS is_occupied,
       CASE WHEN b.state = 'cancelled' THEN 1 ELSE 0 END AS is_cancelled
FROM booked_night n
JOIN booking b      ON b.booking_id = n.booking_id
JOIN fee_schedule f ON f.schedule_id = b.schedule_id;

CREATE VIEW mart_fact_ledger_line AS
SELECT e.txn_id, e.line_no, t.booking_id, b.listing_id, l.host_id,
       SUBSTR(CAST(t.posted_at AS CHAR(19)), 1, 7) AS posted_month,
       t.kind AS event_kind, a.account_kind, e.signed_cents
FROM ledger_entry e
JOIN ledger_txn t     ON t.txn_id = e.txn_id
JOIN ledger_account a ON a.account_id = e.account_id
JOIN booking b        ON b.booking_id = t.booking_id
JOIN listing l        ON l.listing_id = b.listing_id;
