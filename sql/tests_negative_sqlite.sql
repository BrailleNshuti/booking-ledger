-- SQLite-only type-domain negative tests; server input coercion differs.

-- @test S01 | R11 | ledger_entry | ck_ledger_entry_nonzero | non-integer or out-of-range signed cents
BEGIN;

-- @fails
INSERT INTO ledger_entry VALUES(1,99,1,0.5);
ROLLBACK;

-- @test S02 | R11 | ledger_entry | ck_ledger_entry_nonzero | non-integer or out-of-range signed cents
BEGIN;

-- @fails
INSERT INTO ledger_entry VALUES(1,99,1,'not-money');
ROLLBACK;

-- @test S03 | R11 | ledger_entry | ck_ledger_entry_nonzero | non-integer or out-of-range signed cents
BEGIN;

-- @fails
INSERT INTO ledger_entry VALUES(1,99,1,2147483648);
ROLLBACK;

-- @test S04 | R11 | ledger_entry | ck_ledger_entry_nonzero | non-integer or out-of-range signed cents
BEGIN;

-- @fails
INSERT INTO ledger_entry VALUES(1,99,1,-2147483649);
ROLLBACK;

-- @test S05 | R11 | nightly_offer | ck_nightly_offer_price | non-integral or oversized price
BEGIN;

-- @fails
UPDATE nightly_offer SET price_cents=10000.25 WHERE listing_id=1 AND stay_date='2026-03-16' AND plan_id=1;
ROLLBACK;

-- @test S06 | R11 | nightly_offer | ck_nightly_offer_price | non-integral or oversized price
BEGIN;

-- @fails
UPDATE nightly_offer SET price_cents='not-money' WHERE listing_id=1 AND stay_date='2026-03-16' AND plan_id=1;
ROLLBACK;

-- @test S07 | R11 | nightly_offer | ck_nightly_offer_price | non-integral or oversized price
BEGIN;

-- @fails
UPDATE nightly_offer SET price_cents=2147483648 WHERE listing_id=1 AND stay_date='2026-03-16' AND plan_id=1;
ROLLBACK;

-- @test S08 | R11 | booked_night | ck_booked_night_price | non-integral or oversized price
BEGIN;

-- @fails
UPDATE booked_night SET agreed_cents=10000.25 WHERE booking_id=1 AND stay_date='2026-03-16';
ROLLBACK;

-- @test S09 | R11 | booked_night | ck_booked_night_price | non-integral or oversized price
BEGIN;

-- @fails
UPDATE booked_night SET agreed_cents='not-money' WHERE booking_id=1 AND stay_date='2026-03-16';
ROLLBACK;

-- @test S10 | R11 | booked_night | ck_booked_night_price | non-integral or oversized price
BEGIN;

-- @fails
UPDATE booked_night SET agreed_cents=2147483648 WHERE booking_id=1 AND stay_date='2026-03-16';
ROLLBACK;

-- @test S11 | R11 | payment | ck_payment_amount | non-integral or oversized payment
BEGIN;
INSERT INTO ledger_txn VALUES(1001,1,'r5-payment','refund','2026-03-28 10:00:00','EUR');
-- @fails
INSERT INTO payment VALUES(1001,1,1,'tok_synthetic_0020','r5-payment',0.5,22400);
ROLLBACK;

-- @test S12 | R11 | payout | ck_payout_amount | non-integral or oversized payout
BEGIN;
INSERT INTO ledger_txn VALUES(1002,4,'r5-payout','payout','2026-04-07 16:00:00','EUR');
-- @fails
INSERT INTO payout VALUES(1002,4,'r5-payout',0.5);
ROLLBACK;

-- @test S13 | R11 | payment | ck_payment_amount | non-integral or oversized payment
BEGIN;
INSERT INTO ledger_txn VALUES(1001,1,'r5-payment','refund','2026-03-28 10:00:00','EUR');
-- @fails
INSERT INTO payment VALUES(1001,1,1,'tok_synthetic_0020','r5-payment','not-money',22400);
ROLLBACK;

-- @test S14 | R11 | payout | ck_payout_amount | non-integral or oversized payout
BEGIN;
INSERT INTO ledger_txn VALUES(1002,4,'r5-payout','payout','2026-04-07 16:00:00','EUR');
-- @fails
INSERT INTO payout VALUES(1002,4,'r5-payout','not-money');
ROLLBACK;

-- @test S15 | R11 | payment | ck_payment_amount | non-integral or oversized payment
BEGIN;
INSERT INTO ledger_txn VALUES(1001,1,'r5-payment','refund','2026-03-28 10:00:00','EUR');
-- @fails
INSERT INTO payment VALUES(1001,1,1,'tok_synthetic_0020','r5-payment',2147483648,22400);
ROLLBACK;

-- @test S16 | R11 | payout | ck_payout_amount | non-integral or oversized payout
BEGIN;
INSERT INTO ledger_txn VALUES(1002,4,'r5-payout','payout','2026-04-07 16:00:00','EUR');
-- @fails
INSERT INTO payout VALUES(1002,4,'r5-payout',2147483648);
ROLLBACK;

-- @test S17 | R11 | booking | ck_booking_party | fractional integer quantity
BEGIN;

-- @fails
UPDATE booking SET party_size=1.5 WHERE booking_id=4;
ROLLBACK;

-- @test S18 | R11 | rate_plan | ck_rate_plan_min_nights | fractional integer quantity
BEGIN;

-- @fails
UPDATE rate_plan SET min_nights=1.5 WHERE plan_id=1;
ROLLBACK;

-- @test S19 | R11 | fee_schedule | ck_fee_schedule_guest_bps | fractional integer quantity
BEGIN;

-- @fails
INSERT INTO fee_schedule VALUES(999,'2027-01-01',1200.5,300);
ROLLBACK;

-- @test S20 | R13 | payment | ck_payment_refund_cap | copied charge cap must be integer cents
BEGIN;
INSERT INTO ledger_txn VALUES(1003,1,'r5-cap','refund','2026-03-28 10:00:00','EUR');
-- @fails
INSERT INTO payment VALUES(1003,1,1,'tok_synthetic_0020','r5-cap',100,22400.5);
ROLLBACK;

-- @test S21 | R11 | fee_schedule | ck_fee_schedule_host_bps | host fee basis points must be integer
BEGIN;
-- @fails
INSERT INTO fee_schedule VALUES(999,'2027-01-01',1200,300.5);
ROLLBACK;

-- @test S22 | R3 | listing | ck_listing_capacity | capacity must be whole quantity
BEGIN;
-- @fails
UPDATE listing SET capacity=2.5 WHERE listing_id=1;
ROLLBACK;

-- @test S23 | R3 | listing_photo | ck_listing_photo_order | photo position must be whole quantity
BEGIN;
-- @fails
UPDATE listing_photo SET sort_order=1.5 WHERE photo_id=1;
ROLLBACK;

-- @test S24 | R15 | review | ck_review_stars | stars must be integer
BEGIN;
-- @fails
UPDATE review SET stars=3.5 WHERE review_id=1;
ROLLBACK;

-- @test S25 | R14 | ledger_entry | ck_ledger_entry_line_no | ledger line number must be integer
BEGIN;
-- @fails
INSERT INTO ledger_entry VALUES(1,99.5,1,100);
ROLLBACK;
