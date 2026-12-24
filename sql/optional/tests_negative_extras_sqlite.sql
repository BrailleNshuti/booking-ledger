-- =====================================================================
-- Booking Ledger - tests_negative_extras_sqlite.sql
-- Project: Booking Ledger (educational prototype)
-- Negative tests for optional/sqlite_extras.sql (same block format as
-- tests_negative.sql).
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

-- @test X04 | R11 | payment | raise:append-only: payment booking charge already posted | a booking is charged once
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

-- REPLACE is an INSERT with a destructive conflict policy. These cases cover
-- every independent uniqueness key, including alternate keys with new txns.
-- @test X08 | R14 | ledger_txn | raise:append-only: ledger_txn txn_id already posted | REPLACE may not rewrite an event PK
BEGIN;
-- @fails
REPLACE INTO ledger_txn VALUES(1,1,'REPLACED-key','charge','2026-03-01 10:00:05','EUR');
ROLLBACK;

-- @test X09 | R14 | ledger_txn | raise:append-only: ledger_txn event_key already posted | new txn ID cannot replace existing event key
BEGIN;
-- @fails
REPLACE INTO ledger_txn VALUES(915,1,'B0001-charge','charge','2026-03-01 10:00:05','EUR');
ROLLBACK;

-- @test X10 | R14 | ledger_entry | raise:append-only: ledger_entry line already posted | REPLACE cannot rewrite a posted line
BEGIN;
-- @fails
REPLACE INTO ledger_entry VALUES(1,2,3,-19000);
ROLLBACK;

-- @test X11 | R14 | payment | raise:append-only: payment txn_id already posted | REPLACE cannot rewrite a posted refund or its counter
BEGIN;
-- @fails
REPLACE INTO payment VALUES(9,2,6,'tok_synthetic_0021','pi_r4_replaced',5601,22400);
ROLLBACK;

-- @test X12 | R14 | payment | raise:append-only: payment processor_ref already posted | new txn cannot replace existing processor reference
BEGIN;
INSERT INTO ledger_txn VALUES(916,2,'R4-refund-new-ref','refund','2026-03-28 10:00:00','EUR');
-- @fails
REPLACE INTO payment VALUES(916,2,6,'tok_synthetic_0021','pi_synthetic_000009',5600,22400);
ROLLBACK;

-- @test X13 | R11 | payment | raise:append-only: payment booking charge already posted | new txn cannot replace a charge via partial unique key
BEGIN;
INSERT INTO ledger_txn VALUES(917,1,'R4-second-charge','charge','2026-03-28 10:00:00','EUR');
-- @fails
REPLACE INTO payment VALUES(917,1,NULL,'tok_synthetic_0020','pi_r4_replace_charge',22400,NULL);
ROLLBACK;

-- @test X14 | R14 | payout | raise:append-only: payout txn_id already posted | REPLACE cannot rewrite original bank transfer
BEGIN;
-- @fails
REPLACE INTO payout VALUES(3,1,'tr_r4_replace',19399);
ROLLBACK;

-- @test X15 | R12 | payout | raise:append-only: payout booking_id already posted | new txn cannot replace original payout via booking
BEGIN;
INSERT INTO ledger_txn VALUES(918,1,'R4-replace-booking-payout','payout','2026-03-28 10:00:00','EUR');
-- @fails
REPLACE INTO payout VALUES(918,1,'tr_r4_replace_booking',19400);
ROLLBACK;

-- @test X16 | R14 | payout | raise:append-only: payout bank_ref already posted | different booking and txn cannot replace bank reference
BEGIN;
INSERT INTO ledger_txn VALUES(919,4,'R4-replace-bank-ref','payout','2026-04-07 10:00:00','EUR');
-- @fails
REPLACE INTO payout VALUES(919,4,'tr_synthetic_000003',19400);
ROLLBACK;

-- @test X17 | R14 | ledger_entry | raise:append-only: ledger_entry line already posted | IGNORE is not a successful retry of a posted line
BEGIN;
-- @fails
INSERT OR IGNORE INTO ledger_entry VALUES(1,2,3,-20000);
ROLLBACK;

-- @test X18 | R11 | fee_schedule | raise:append-only | a used fee revision cannot be changed
BEGIN;
-- @fails
UPDATE fee_schedule SET guest_bps=1300 WHERE schedule_id=21;
ROLLBACK;

-- @test X19 | R11 | fee_schedule | raise:append-only | fee catalogue is append-only, even for an unused new revision
BEGIN;
INSERT INTO fee_schedule VALUES(999,'2027-01-01',1300,400);
-- @fails
DELETE FROM fee_schedule WHERE schedule_id=999;
ROLLBACK;

-- @test X20 | R11 | fee_schedule | raise:append-only: fee_schedule schedule_id already posted | REPLACE cannot rewrite revision key
BEGIN;
-- @fails
REPLACE INTO fee_schedule VALUES(21,'2027-01-01',1300,400);
ROLLBACK;

-- @test X21 | R11 | fee_schedule | raise:append-only: fee_schedule valid_from already posted | alternate unique date cannot replace a revision
BEGIN;
-- @fails
REPLACE INTO fee_schedule SELECT 999,valid_from,1300,400 FROM fee_schedule WHERE schedule_id=21;
ROLLBACK;
