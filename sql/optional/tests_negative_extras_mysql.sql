-- =====================================================================
-- Booking Ledger - tests_negative_extras_mysql.sql
-- Project: Booking Ledger (educational prototype)
-- Negative tests for optional/mysql_extras.sql (same block format as
-- tests_negative.sql). Used for MySQL 8 and MariaDB.
-- =====================================================================

-- @test X01 | R14 | ledger_entry | raise:append-only | a posted ledger line cannot be edited
BEGIN;
-- @fails
UPDATE ledger_entry SET signed_cents = 22401 WHERE txn_id = 1 AND line_no = 1;
ROLLBACK;

-- @test X02 | R14 | payout | raise:append-only | a payout cannot be deleted to hide it
BEGIN;
-- @fails
DELETE FROM payout WHERE booking_id = 1;
ROLLBACK;

-- @test X03 | R13 | payment | raise:refund cap | refunds together cannot exceed the charge (112 + 113 > 224)
-- Booking 2 already has refunds of 2 x EUR 56. A third refund of EUR 113
-- passes the per-row cap (113 <= 224) but not the cumulative one.
BEGIN;
INSERT INTO ledger_txn (txn_id, booking_id, event_key, kind, posted_at, currency)
VALUES (910, 2, 'TEST-third-refund', 'refund', '2026-03-28 10:00:00', 'EUR');
-- @fails
INSERT INTO payment (txn_id, booking_id, charge_txn_id, card_token, processor_ref, amount_cents, charge_amount_cents)
VALUES (910, 2, 6, 'tok_synthetic_0021', 'pi_test_910', 11300, 22400);
ROLLBACK;

-- @test X04 | R11 | payment | raise:one charge per booking | a booking is charged once
BEGIN;
INSERT INTO ledger_txn (txn_id, booking_id, event_key, kind, posted_at, currency)
VALUES (911, 1, 'TEST-second-charge', 'charge', '2026-03-28 10:00:00', 'EUR');
-- @fails
INSERT INTO payment (txn_id, booking_id, charge_txn_id, card_token, processor_ref, amount_cents, charge_amount_cents)
VALUES (911, 1, NULL, 'tok_synthetic_0020', 'pi_test_911', 100, NULL);
ROLLBACK;

-- @test X07 | R13 | payment | raise:refund cap | a refund must reference an original charge, not another refund
BEGIN;
INSERT INTO ledger_txn (txn_id, booking_id, event_key, kind, posted_at, currency)
VALUES (914, 1, 'TEST-nested-refund', 'refund', '2026-03-28 10:00:00', 'EUR');
-- @fails
INSERT INTO payment (txn_id, booking_id, charge_txn_id, card_token, processor_ref, amount_cents, charge_amount_cents)
VALUES (914, 1, 4, 'tok_synthetic_0020', 'pi_test_914', 100, 11200);
ROLLBACK;
