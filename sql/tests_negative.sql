-- =====================================================================
-- Booking Ledger - tests_negative.sql (statements that MUST be rejected)
-- Project: Booking Ledger (educational prototype)
-- Portable: PostgreSQL, MySQL 8, MariaDB, SQLite.
--
-- Each block below is one negative test:
--   -- @test <id> | <requirement> | <table> | <constraint> | <purpose>
--   BEGIN;
--   ...setup statements that must SUCCEED...
--   -- @fails
--   <the one statement that must FAIL with the named constraint>
--   ROLLBACK;
-- tools/run_tests.py runs every block twice: first the setup alone
-- (it must succeed and is rolled back), then setup plus the failing
-- statement (it must fail, and the error text must name the expected
-- constraint). Afterwards it proves that the data is byte-for-byte
-- unchanged. You can also run a block by hand in any SQL client: the
-- statement after "@fails" stops with the constraint error shown.
-- =====================================================================

-- @test N01 | R1 | app_user | uq_app_user_email | an e-mail address registers only once
BEGIN;
-- @fails
INSERT INTO app_user (user_id, email, display_name, joined_at)
VALUES (900, 'hanna.weber@example.org', 'Copy of Hanna', '2026-03-01 10:00:00');
ROLLBACK;

-- @test N02 | R2 | social_contact | ck_social_contact_not_self | an identity cannot be its own contact
BEGIN;
-- @fails
INSERT INTO social_contact (network, from_subject, to_subject)
VALUES ('facebook', 'fb_10020', 'fb_10020');
ROLLBACK;

-- @test N03 | R2 | social_contact | fk_social_contact_to | a contact must be a linked identity
BEGIN;
-- @fails
INSERT INTO social_contact (network, from_subject, to_subject)
VALUES ('facebook', 'fb_10020', 'fb_99999');
ROLLBACK;

-- @test N04 | R3 | listing | ck_listing_capacity | a listing sleeps at least one guest
BEGIN;
-- @fails
INSERT INTO listing (listing_id, host_id, location_id, unit_kind, title, description, capacity, state)
VALUES (900, 1, 3, 'apartment', 'Zero bed flat', 'Invalid test listing.', 0, 'draft');
ROLLBACK;

-- @test N05 | R3 | listing_photo | uq_listing_photo_order | two photos cannot share a display position
BEGIN;
-- @fails
INSERT INTO listing_photo (photo_id, listing_id, image_ref, caption, sort_order)
VALUES (900, 1, 'img/listing-01-x.jpg', 'Duplicate position', 1);
ROLLBACK;

-- @test N06 | R4 | location | ck_location_root | a city must have a parent region
BEGIN;
-- @fails
INSERT INTO location (location_id, parent_id, name, kind)
VALUES (900, NULL, 'Nowhere', 'city');
ROLLBACK;

-- @test N07 | R5 | nightly_offer | pk_nightly_offer | one price per listing, night and plan
BEGIN;
-- @fails
INSERT INTO nightly_offer (listing_id, stay_date, plan_id, price_cents, delegate_id)
VALUES (1, '2026-03-16', 1, 12000, NULL);
ROLLBACK;

-- @test N08 | R5 | nightly_offer | ck_nightly_offer_price | an offered price is positive
BEGIN;
-- @fails
INSERT INTO nightly_offer (listing_id, stay_date, plan_id, price_cents, delegate_id)
VALUES (1, '2026-03-16', 3, 0, NULL);
ROLLBACK;

-- @test N09 | R5 | booked_night | fk_booked_night_offer | T1: A + Monday 16 March + Weekly was never offered
-- A offers Flexible on Monday and Weekly on Tuesday; B offers Weekly on
-- Monday. Every pair (A+Monday, A+Weekly, Monday+Weekly) exists, the
-- triple does not, so the booked night is rejected.
BEGIN;
INSERT INTO booking (booking_id, listing_id, guest_id, schedule_id, booked_at, check_in, check_out,
                     party_size, state, arrival_at, departure_at)
VALUES (900, 1, 23, 21, '2026-03-14 09:00:00', '2026-03-16', '2026-03-17', 1, 'confirmed', NULL, NULL);
-- @fails
INSERT INTO booked_night (booking_id, stay_date, listing_id, plan_id, agreed_cents)
VALUES (900, '2026-03-16', 1, 2, 9000);
ROLLBACK;

-- @test N10 | R6 | nightly_offer | fk_nightly_offer_grant | T2: Alex holds Flexible on A and Weekly on B, not Weekly on A
BEGIN;
-- @fails
UPDATE nightly_offer SET delegate_id = 30
WHERE listing_id = 1 AND stay_date = '2026-03-17' AND plan_id = 2;
ROLLBACK;

-- @test N11 | R6 | rate_delegation | pk_rate_delegation | a grant exists once per user, listing and plan
BEGIN;
-- @fails
INSERT INTO rate_delegation (delegate_id, listing_id, plan_id, granted_at)
VALUES (30, 1, 1, '2026-03-01 09:00:00');
ROLLBACK;

-- @test N12 | R8 | booking | ck_booking_dates | check-out must be after check-in
BEGIN;
-- @fails
INSERT INTO booking (booking_id, listing_id, guest_id, schedule_id, booked_at, check_in, check_out,
                     party_size, state, arrival_at, departure_at)
VALUES (901, 1, 23, 21, '2026-03-14 09:00:00', '2026-04-20', '2026-04-20', 1, 'confirmed', NULL, NULL);
ROLLBACK;

-- @test N13 | R8 | booking | ck_booking_party | a party has at least one guest
BEGIN;
-- @fails
INSERT INTO booking (booking_id, listing_id, guest_id, schedule_id, booked_at, check_in, check_out,
                     party_size, state, arrival_at, departure_at)
VALUES (902, 1, 23, 21, '2026-03-14 09:00:00', '2026-04-20', '2026-04-22', 0, 'confirmed', NULL, NULL);
ROLLBACK;

-- @test N14 | R8 | booked_night | fk_booked_night_booking | the redundant listing_id cannot differ from the booking
-- Booking 1 is for listing 1. The offer (2, 20 March, Flexible) exists,
-- so only the composite key (booking_id, listing_id) can reject this row.
BEGIN;
-- @fails
INSERT INTO booked_night (booking_id, stay_date, listing_id, plan_id, agreed_cents)
VALUES (1, '2026-03-20', 2, 1, 10000);
ROLLBACK;

-- @test N15 | R9 | night_claim | pk_night_claim | double booking: a 2-night stay of which one night is taken
-- Booking 903 wants 17 and 18 March on listing 1. The 18th is free and
-- is claimed in the setup; the 17th is held by booking 1. The claim
-- fails and the whole attempt (booking, nights, the 18th) rolls back.
BEGIN;
INSERT INTO booking (booking_id, listing_id, guest_id, schedule_id, booked_at, check_in, check_out,
                     party_size, state, arrival_at, departure_at)
VALUES (903, 1, 24, 21, '2026-03-10 09:00:00', '2026-03-17', '2026-03-19', 2, 'confirmed', NULL, NULL);
INSERT INTO booked_night (booking_id, stay_date, listing_id, plan_id, agreed_cents)
VALUES (903, '2026-03-17', 1, 1, 10000), (903, '2026-03-18', 1, 1, 10000);
INSERT INTO night_claim (listing_id, stay_date, booking_id) VALUES (1, '2026-03-18', 903);
-- @fails
INSERT INTO night_claim (listing_id, stay_date, booking_id) VALUES (1, '2026-03-17', 903);
ROLLBACK;

-- @test N16 | R9 | night_claim | fk_night_claim_booking | a claim must be for the booking's own listing
-- Booking 3 (listing 1, cancelled) still has its booked night 6 April but
-- no claim. Claiming that night on listing 2 is rejected.
BEGIN;
-- @fails
INSERT INTO night_claim (listing_id, stay_date, booking_id) VALUES (2, '2026-04-06', 3);
ROLLBACK;

-- @test N17 | R10 | booking | ck_booking_cancelled | a stay that has started cannot be cancelled
BEGIN;
-- @fails
UPDATE booking SET state = 'cancelled' WHERE booking_id = 1;
ROLLBACK;

-- @test N18 | R11 | fee_schedule | ck_fee_schedule_guest_bps | a fee cannot exceed 100 percent
BEGIN;
-- @fails
INSERT INTO fee_schedule (schedule_id, valid_from, guest_bps, host_bps)
VALUES (900, '2026-06-01', 20000, 300);
ROLLBACK;

-- @test N19 | R11 | ledger_txn | ck_ledger_txn_currency | every event is in EUR
BEGIN;
-- @fails
INSERT INTO ledger_txn (txn_id, booking_id, event_key, kind, posted_at, currency)
VALUES (900, 1, 'TEST-usd', 'charge', '2026-03-01 10:00:00', 'USD');
ROLLBACK;

-- @test N20 | R12 | payout | uq_payout_booking | a booking is paid out once
BEGIN;
INSERT INTO ledger_txn (txn_id, booking_id, event_key, kind, posted_at, currency)
VALUES (901, 1, 'TEST-second-payout', 'payout', '2026-03-28 10:00:00', 'EUR');
-- @fails
INSERT INTO payout (txn_id, booking_id, bank_ref, amount_cents) VALUES (901, 1, 'tr_test_901', 100);
ROLLBACK;

-- @test N21 | R13 | payment | ck_payment_refund_cap | a refund cannot exceed the original charge (EUR 300 > 224)
BEGIN;
INSERT INTO ledger_txn (txn_id, booking_id, event_key, kind, posted_at, currency)
VALUES (902, 1, 'TEST-big-refund', 'refund', '2026-03-28 10:00:00', 'EUR');
-- @fails
INSERT INTO payment (txn_id, booking_id, charge_txn_id, card_token, processor_ref, amount_cents, charge_amount_cents)
VALUES (902, 1, 1, 'tok_synthetic_0020', 'pi_test_902', 30000, 22400);
ROLLBACK;

-- @test N22 | R13 | payment | fk_payment_refunds | a refund cannot fake the charged amount to pass the cap
BEGIN;
INSERT INTO ledger_txn (txn_id, booking_id, event_key, kind, posted_at, currency)
VALUES (903, 1, 'TEST-fake-cap', 'refund', '2026-03-28 10:00:00', 'EUR');
-- @fails
INSERT INTO payment (txn_id, booking_id, charge_txn_id, card_token, processor_ref, amount_cents, charge_amount_cents)
VALUES (903, 1, 1, 'tok_synthetic_0020', 'pi_test_903', 30000, 99999);
ROLLBACK;

-- @test N23 | R13 | payment | fk_payment_refunds | a refund must point to a charge of the same booking
-- txn 6 is the charge of booking 2; the refund is for booking 1.
BEGIN;
INSERT INTO ledger_txn (txn_id, booking_id, event_key, kind, posted_at, currency)
VALUES (904, 1, 'TEST-wrong-booking', 'refund', '2026-03-28 10:00:00', 'EUR');
-- @fails
INSERT INTO payment (txn_id, booking_id, charge_txn_id, card_token, processor_ref, amount_cents, charge_amount_cents)
VALUES (904, 1, 6, 'tok_synthetic_0020', 'pi_test_904', 5000, 22400);
ROLLBACK;

-- @test N24 | R14 | ledger_txn | uq_ledger_txn_event_key | reusing an event key with another payload is rejected
BEGIN;
-- @fails
INSERT INTO ledger_txn (txn_id, booking_id, event_key, kind, posted_at, currency)
VALUES (905, 1, 'B0001-charge', 'charge', '2026-03-02 12:00:00', 'EUR');
ROLLBACK;

-- @test N25 | R14 | ledger_entry | ck_ledger_entry_nonzero | a ledger line is never zero
BEGIN;
INSERT INTO ledger_txn (txn_id, booking_id, event_key, kind, posted_at, currency)
VALUES (906, 1, 'TEST-zero-line', 'refund', '2026-03-28 10:00:00', 'EUR');
-- @fails
INSERT INTO ledger_entry (txn_id, line_no, account_id, signed_cents) VALUES (906, 1, 1, 0);
ROLLBACK;

-- @test N26 | R14 | ledger_account | ck_ledger_account_owner | a host account needs a host
BEGIN;
-- @fails
INSERT INTO ledger_account (account_id, account_code, account_kind, host_id)
VALUES (900, 'HOST-XX-PAYABLE', 'host_payable', NULL);
ROLLBACK;

-- @test N27 | R15 | review | ck_review_not_self | nobody reviews themselves
BEGIN;
-- @fails
INSERT INTO review (review_id, booking_id, author_id, subject_id, stars, body, written_at)
VALUES (900, 3, 22, 22, 5, 'Self review', '2026-04-10 10:00:00');
ROLLBACK;

-- @test N28 | R15 | review | uq_review_booking_author | one review per author and stay
BEGIN;
-- @fails
INSERT INTO review (review_id, booking_id, author_id, subject_id, stars, body, written_at)
VALUES (901, 1, 20, 1, 4, 'Second review of the same stay', '2026-03-21 10:00:00');
ROLLBACK;

-- @test N29 | R15 | review | ck_review_stars | ratings run from one to five stars
BEGIN;
-- @fails
INSERT INTO review (review_id, booking_id, author_id, subject_id, stars, body, written_at)
VALUES (902, 3, 22, 1, 6, 'Six stars', '2026-04-10 10:00:00');
ROLLBACK;
