-- =====================================================================
-- Booking Ledger - tests.sql (self-checking positive assertions)
-- Project: Booking Ledger (educational prototype)
-- Load after schema.sql, seed.sql and views.sql. Portable: PostgreSQL,
-- MySQL 8, MariaDB, SQLite. Every assertion is tagged with the
-- requirement it proves (R1-R16) and writes one row into test_result.
-- The final SELECT lists PASS / FAIL per assertion and a summary line.
-- A "violations" check counts rows that break a rule; it must be 0.
-- The table test_result is dropped at the end, so the database again
-- contains exactly the 24 model tables.
-- Constraint violations that must be REJECTED are in tests_negative.sql.
-- =====================================================================

DROP TABLE IF EXISTS test_result;
CREATE TABLE test_result (
    test_id     VARCHAR(8)    NOT NULL,
    req         VARCHAR(12)   NOT NULL,
    check_name  VARCHAR(120)  NOT NULL,
    op          VARCHAR(2)    NOT NULL,
    expected    DECIMAL(18,2) NOT NULL,
    actual      DECIMAL(18,2),
    CONSTRAINT pk_test_result PRIMARY KEY (test_id)
);

-- ---------------------------------------------------------------------
-- C01-C24  Brief: every table holds at least 20 rows
-- ---------------------------------------------------------------------
INSERT INTO test_result SELECT 'C01', 'Brief', 'rows in app_user >= 20',        '>=', 20, COUNT(*) FROM app_user;
INSERT INTO test_result SELECT 'C02', 'Brief', 'rows in guest_profile >= 20',   '>=', 20, COUNT(*) FROM guest_profile;
INSERT INTO test_result SELECT 'C03', 'Brief', 'rows in host_profile >= 20',    '>=', 20, COUNT(*) FROM host_profile;
INSERT INTO test_result SELECT 'C04', 'Brief', 'rows in social_identity >= 20', '>=', 20, COUNT(*) FROM social_identity;
INSERT INTO test_result SELECT 'C05', 'Brief', 'rows in social_contact >= 20',  '>=', 20, COUNT(*) FROM social_contact;
INSERT INTO test_result SELECT 'C06', 'Brief', 'rows in location >= 20',        '>=', 20, COUNT(*) FROM location;
INSERT INTO test_result SELECT 'C07', 'Brief', 'rows in listing >= 20',         '>=', 20, COUNT(*) FROM listing;
INSERT INTO test_result SELECT 'C08', 'Brief', 'rows in listing_photo >= 20',   '>=', 20, COUNT(*) FROM listing_photo;
INSERT INTO test_result SELECT 'C09', 'Brief', 'rows in amenity >= 20',         '>=', 20, COUNT(*) FROM amenity;
INSERT INTO test_result SELECT 'C10', 'Brief', 'rows in listing_amenity >= 20', '>=', 20, COUNT(*) FROM listing_amenity;
INSERT INTO test_result SELECT 'C11', 'Brief', 'rows in calendar_day >= 20',    '>=', 20, COUNT(*) FROM calendar_day;
INSERT INTO test_result SELECT 'C12', 'Brief', 'rows in rate_plan >= 20',       '>=', 20, COUNT(*) FROM rate_plan;
INSERT INTO test_result SELECT 'C13', 'Brief', 'rows in rate_delegation >= 20', '>=', 20, COUNT(*) FROM rate_delegation;
INSERT INTO test_result SELECT 'C14', 'Brief', 'rows in nightly_offer >= 20',   '>=', 20, COUNT(*) FROM nightly_offer;
INSERT INTO test_result SELECT 'C15', 'Brief', 'rows in fee_schedule >= 20',    '>=', 20, COUNT(*) FROM fee_schedule;
INSERT INTO test_result SELECT 'C16', 'Brief', 'rows in booking >= 20',         '>=', 20, COUNT(*) FROM booking;
INSERT INTO test_result SELECT 'C17', 'Brief', 'rows in booked_night >= 20',    '>=', 20, COUNT(*) FROM booked_night;
INSERT INTO test_result SELECT 'C18', 'Brief', 'rows in night_claim >= 20',     '>=', 20, COUNT(*) FROM night_claim;
INSERT INTO test_result SELECT 'C19', 'Brief', 'rows in ledger_account >= 20',  '>=', 20, COUNT(*) FROM ledger_account;
INSERT INTO test_result SELECT 'C20', 'Brief', 'rows in ledger_txn >= 20',      '>=', 20, COUNT(*) FROM ledger_txn;
INSERT INTO test_result SELECT 'C21', 'Brief', 'rows in ledger_entry >= 20',    '>=', 20, COUNT(*) FROM ledger_entry;
INSERT INTO test_result SELECT 'C22', 'Brief', 'rows in payment >= 20',         '>=', 20, COUNT(*) FROM payment;
INSERT INTO test_result SELECT 'C23', 'Brief', 'rows in payout >= 20',          '>=', 20, COUNT(*) FROM payout;
INSERT INTO test_result SELECT 'C24', 'Brief', 'rows in review >= 20',          '>=', 20, COUNT(*) FROM review;

-- ---------------------------------------------------------------------
-- R1 Accounts and profiles
-- ---------------------------------------------------------------------
-- T01: one account can hold both the guest and the host role.
INSERT INTO test_result SELECT 'T01', 'R1', 'users holding both guest and host profile', '>=', 1, COUNT(*)
FROM guest_profile g JOIN host_profile h ON h.user_id = g.user_id;

-- ---------------------------------------------------------------------
-- R2 Ratings visible through direct social contacts
-- ---------------------------------------------------------------------
-- T02: viewer 33 sees ratings of host 1 written by its direct contacts only.
INSERT INTO test_result SELECT 'T02', 'R2', 'ratings of host 1 visible to viewer 33 (contacts only)', '=', 2, COUNT(*)
FROM review r
WHERE r.subject_id = 1 AND EXISTS (
    SELECT 1 FROM social_identity ai JOIN social_contact c ON c.network=ai.network AND c.to_subject=ai.subject
    JOIN social_identity vi ON vi.network=c.network AND vi.subject=c.from_subject
    WHERE ai.user_id=r.author_id AND vi.user_id=33);
-- T03: the third rating of host 1 (author 20, not a contact) is excluded.
INSERT INTO test_result SELECT 'T03', 'R2', 'all ratings of host 1 (one author is not a contact)', '=', 3, COUNT(*)
FROM review WHERE subject_id = 1;
INSERT INTO test_result SELECT 'T04', 'R2', 'average stars of host 1 seen by viewer 33', '=', 5, AVG(r.stars)
FROM review r
WHERE r.subject_id = 1 AND EXISTS (
    SELECT 1 FROM social_identity ai JOIN social_contact c ON c.network=ai.network AND c.to_subject=ai.subject
    JOIN social_identity vi ON vi.network=c.network AND vi.subject=c.from_subject
    WHERE ai.user_id=r.author_id AND vi.user_id=33);

-- ---------------------------------------------------------------------
-- R3 Hosts and listings
-- ---------------------------------------------------------------------
INSERT INTO test_result SELECT 'T05', 'R3', 'violations: published listing without photo', '=', 0, COUNT(*)
FROM listing l
WHERE l.state = 'published'
  AND NOT EXISTS (SELECT 1 FROM listing_photo p WHERE p.listing_id = l.listing_id);
INSERT INTO test_result SELECT 'T06', 'R3', 'violations: booking on a listing that is not published', '=', 0, COUNT(*)
FROM booking b JOIN listing l ON l.listing_id = b.listing_id
WHERE l.state <> 'published';

-- ---------------------------------------------------------------------
-- R4 Recursive location hierarchy
-- ---------------------------------------------------------------------
-- T07: walking up from listing 1 (Bonn) reaches Germany at depth 2.
INSERT INTO test_result SELECT 'T07', 'R4', 'listing 1 resolves to Germany at depth 2 (recursive CTE)', '=', 2,
(WITH RECURSIVE up (location_id, parent_id, name, depth) AS (
     SELECT c.location_id, c.parent_id, c.name, 0
     FROM location c JOIN listing l ON l.location_id = c.location_id
     WHERE l.listing_id = 1
     UNION ALL
     SELECT p.location_id, p.parent_id, p.name, u.depth + 1
     FROM location p JOIN up u ON p.location_id = u.parent_id WHERE u.depth < 3)
 SELECT MAX(depth) FROM up WHERE name = 'Germany' AND parent_id IS NULL);
-- T08: every listing reaches exactly one country root.
INSERT INTO test_result SELECT 'T08', 'R4', 'listings that reach a country root', '=', 24,
(WITH RECURSIVE up (listing_id, location_id, parent_id, kind) AS (
     SELECT l.listing_id, c.location_id, c.parent_id, c.kind
     FROM listing l JOIN location c ON c.location_id = l.location_id
     UNION
     SELECT u.listing_id, p.location_id, p.parent_id, p.kind
     FROM location p JOIN up u ON p.location_id = u.parent_id)
 SELECT COUNT(DISTINCT listing_id) FROM up WHERE kind = 'country' AND parent_id IS NULL);
INSERT INTO test_result SELECT 'T09', 'R4', 'violations: city not under region or region not under country', '=', 0, COUNT(*)
FROM location c JOIN location p ON p.location_id = c.parent_id
WHERE (c.kind = 'city' AND p.kind <> 'region') OR (c.kind = 'region' AND p.kind <> 'country');
INSERT INTO test_result SELECT 'T10', 'R4', 'violations: listing not located in a city', '=', 0, COUNT(*)
FROM listing l JOIN location c ON c.location_id = l.location_id WHERE c.kind <> 'city';

-- ---------------------------------------------------------------------
-- R5 Ternary T1 nightly_offer = listing x calendar_day x rate_plan
-- ---------------------------------------------------------------------
-- T11: three-table lookup of the offers of A and B on Monday 16 March.
INSERT INTO test_result SELECT 'T11', 'R5', 'offers of listings 1 and 2 on 2026-03-16 (3-way join)', '=', 3, COUNT(*)
FROM nightly_offer o
JOIN listing l    ON l.listing_id = o.listing_id
JOIN rate_plan rp ON rp.plan_id = o.plan_id
WHERE o.stay_date = '2026-03-16' AND o.listing_id IN (1, 2);
-- T12: the pair-only combination A + Monday + Weekly was never offered.
INSERT INTO test_result SELECT 'T12', 'R5', 'offer A + 2026-03-16 + Weekly does not exist', '=', 0, COUNT(*)
FROM nightly_offer o JOIN rate_plan rp ON rp.plan_id = o.plan_id
WHERE o.listing_id = 1 AND o.stay_date = '2026-03-16' AND rp.name = 'Weekly';
INSERT INTO test_result SELECT 'T13', 'R5', 'violations: booked night without matching offer', '=', 0, COUNT(*)
FROM booked_night n
WHERE NOT EXISTS (SELECT 1 FROM nightly_offer o WHERE o.listing_id = n.listing_id
                  AND o.stay_date = n.stay_date AND o.plan_id = n.plan_id);

-- ---------------------------------------------------------------------
-- R6 Ternary T2 rate_delegation = app_user x listing x rate_plan
-- ---------------------------------------------------------------------
INSERT INTO test_result SELECT 'T14', 'R6', 'Alex (30) may edit Flexible on A (grant exists)', '=', 1, COUNT(*)
FROM rate_delegation d JOIN rate_plan rp ON rp.plan_id = d.plan_id
WHERE d.delegate_id = 30 AND d.listing_id = 1 AND rp.name = 'Flexible';
INSERT INTO test_result SELECT 'T15', 'R6', 'Alex (30) may NOT edit Weekly on A (no grant)', '=', 0, COUNT(*)
FROM rate_delegation d JOIN rate_plan rp ON rp.plan_id = d.plan_id
WHERE d.delegate_id = 30 AND d.listing_id = 1 AND rp.name = 'Weekly';
INSERT INTO test_result SELECT 'T16', 'R6', 'violations: delegate is the owner of the listing', '=', 0, COUNT(*)
FROM rate_delegation d JOIN listing l ON l.listing_id = d.listing_id WHERE l.host_id = d.delegate_id;
INSERT INTO test_result SELECT 'T17', 'R6', 'offers priced by a delegate (each backed by a grant)', '>=', 1, COUNT(*)
FROM nightly_offer o JOIN rate_delegation d
  ON d.delegate_id = o.delegate_id AND d.listing_id = o.listing_id AND d.plan_id = o.plan_id;

-- ---------------------------------------------------------------------
-- R7 Expected income calculator
-- ---------------------------------------------------------------------
-- T18: 2 nights x EUR 100 (listing 1, Flexible, 20-21 April) at 80 %
--      occupancy and the current 3 % host fee = EUR 155.20.
INSERT INTO test_result SELECT 'T18', 'R7', 'expected income EUR (2 x 100, 80 %, 3 % host fee)', '=', 155.20,
ROUND(SUM(o.price_cents) * 8000 * (10000 - MAX(f.host_bps)) / 10000000000.0, 2)
FROM nightly_offer o
JOIN rate_plan rp ON rp.plan_id = o.plan_id
JOIN fee_schedule f ON f.valid_from = (SELECT MAX(valid_from) FROM fee_schedule)
WHERE o.listing_id = 1 AND rp.name = 'Flexible'
  AND o.stay_date BETWEEN '2026-04-20' AND '2026-04-21';

-- ---------------------------------------------------------------------
-- R8 Reservations
-- ---------------------------------------------------------------------
-- T19: every booking has at least one booked night, the first night is
--      check_in, no night lies outside [check_in, check_out), and there are
--      as many nights as calendar days in the span. Together with T73 (last
--      night = day before check_out) and T74 (the calendar has no gaps and
--      covers every span) this proves that every night of the stay is booked.
INSERT INTO test_result SELECT 'T19', 'R8', 'violations: booked nights do not cover check_in..check_out-1', '=', 0, COUNT(*)
FROM booking b
WHERE NOT EXISTS (SELECT 1 FROM booked_night n WHERE n.booking_id = b.booking_id)
   OR (SELECT MIN(n.stay_date) FROM booked_night n WHERE n.booking_id = b.booking_id) <> b.check_in
   OR (SELECT COUNT(*) FROM booked_night n WHERE n.booking_id = b.booking_id
        AND (n.stay_date < b.check_in OR n.stay_date >= b.check_out)) > 0
   OR (SELECT COUNT(*) FROM booked_night n WHERE n.booking_id = b.booking_id)
   <> (SELECT COUNT(*) FROM calendar_day d WHERE d.stay_date >= b.check_in AND d.stay_date < b.check_out);
INSERT INTO test_result SELECT 'T20', 'R8', 'violations: party size above listing capacity', '=', 0, COUNT(*)
FROM booking b JOIN listing l ON l.listing_id = b.listing_id WHERE b.party_size > l.capacity;
INSERT INTO test_result SELECT 'T21', 'R8', 'violations: guest books own listing', '=', 0, COUNT(*)
FROM booking b JOIN listing l ON l.listing_id = b.listing_id WHERE l.host_id = b.guest_id;
INSERT INTO test_result SELECT 'T22', 'R8', 'violations: booked_night.listing_id differs from booking', '=', 0, COUNT(*)
FROM booked_night n JOIN booking b ON b.booking_id = n.booking_id WHERE n.listing_id <> b.listing_id;

-- ---------------------------------------------------------------------
-- R9 No double booking / R10 cancellation releases nights
-- ---------------------------------------------------------------------
INSERT INTO test_result SELECT 'T23', 'R9', 'violations: active booking night without its claim', '=', 0, COUNT(*)
FROM booked_night n JOIN booking b ON b.booking_id = n.booking_id
WHERE b.state <> 'cancelled'
  AND NOT EXISTS (SELECT 1 FROM night_claim c WHERE c.listing_id = n.listing_id
                  AND c.stay_date = n.stay_date AND c.booking_id = n.booking_id);
INSERT INTO test_result SELECT 'T24', 'R10', 'violations: cancelled booking still holds a claim', '=', 0, COUNT(*)
FROM night_claim c JOIN booking b ON b.booking_id = c.booking_id WHERE b.state = 'cancelled';
INSERT INTO test_result SELECT 'T25', 'R10', 'listing 1 on 2026-04-06: booked nights (cancelled + rebooked)', '=', 2, COUNT(*)
FROM booked_night WHERE listing_id = 1 AND stay_date = '2026-04-06';
INSERT INTO test_result SELECT 'T26', 'R10', 'listing 1 on 2026-04-06: claim held by rebooking 4', '=', 4, MAX(booking_id)
FROM night_claim WHERE listing_id = 1 AND stay_date = '2026-04-06';

-- ---------------------------------------------------------------------
-- R11 Card charge and fees (12 % guest, 3 % host, half up per night)
-- ---------------------------------------------------------------------
INSERT INTO test_result SELECT 'T27', 'R11', 'violations: fee schedule is not the latest valid at booking', '=', 0, COUNT(*)
FROM booking b JOIN fee_schedule f ON f.schedule_id = b.schedule_id
WHERE f.valid_from > b.booked_at
   OR EXISTS (SELECT 1 FROM fee_schedule f2
              WHERE f2.valid_from > f.valid_from AND f2.valid_from <= b.booked_at);
INSERT INTO test_result SELECT 'T28', 'R11', 'violations: charge <> room + guest fee rounded per night', '=', 0, COUNT(*)
FROM payment p
JOIN (SELECT n.booking_id,
             SUM(n.agreed_cents) AS room_cents,
             SUM(ROUND(CAST(n.agreed_cents AS DECIMAL(18,0)) * f.guest_bps / 10000.0, 0)) AS guest_fee_cents
      FROM booked_night n
      JOIN booking b      ON b.booking_id = n.booking_id
      JOIN fee_schedule f ON f.schedule_id = b.schedule_id
      GROUP BY n.booking_id) x ON x.booking_id = p.booking_id
WHERE p.charge_txn_id IS NULL AND p.amount_cents <> x.room_cents + x.guest_fee_cents;
INSERT INTO test_result SELECT 'T29', 'R11', 'violations: host fee event <> host fee rounded per night', '=', 0, COUNT(*)
FROM ledger_txn t
JOIN (SELECT n.booking_id, SUM(ROUND(CAST(n.agreed_cents AS DECIMAL(18,0)) * f.host_bps / 10000.0, 0)) AS host_fee_cents
      FROM booked_night n
      JOIN booking b      ON b.booking_id = n.booking_id
      JOIN fee_schedule f ON f.schedule_id = b.schedule_id
      GROUP BY n.booking_id) x ON x.booking_id = t.booking_id
WHERE t.kind = 'host_fee'
  AND x.host_fee_cents <> (SELECT -SUM(e.signed_cents) FROM ledger_entry e
                           JOIN ledger_account a ON a.account_id = e.account_id
                           WHERE e.txn_id = t.txn_id AND a.account_kind = 'fee_revenue');
-- Worked example, booking 1: guest pays 224, host earns 194, platform keeps 30.
INSERT INTO test_result SELECT 'T30', 'R11', 'booking 1: guest charged (cents)', '=', 22400, amount_cents
FROM payment WHERE booking_id = 1 AND charge_txn_id IS NULL;
INSERT INTO test_result SELECT 'T31', 'R11', 'booking 1: host earns before refunds (cents)', '=', 19400, -SUM(e.signed_cents)
FROM ledger_entry e JOIN ledger_txn t ON t.txn_id = e.txn_id
JOIN ledger_account a ON a.account_id = e.account_id
WHERE t.booking_id = 1 AND t.kind IN ('charge', 'host_fee') AND a.account_kind = 'host_payable';
INSERT INTO test_result SELECT 'T32', 'R11', 'booking 1: platform fees before refunds (cents)', '=', 3000, -SUM(e.signed_cents)
FROM ledger_entry e JOIN ledger_txn t ON t.txn_id = e.txn_id
JOIN ledger_account a ON a.account_id = e.account_id
WHERE t.booking_id = 1 AND t.kind IN ('charge', 'host_fee') AND a.account_kind = 'fee_revenue';

-- ---------------------------------------------------------------------
-- R12 Delayed payout (the 24-hour rule is in tests_time_*.sql)
-- ---------------------------------------------------------------------
INSERT INTO test_result SELECT 'T33', 'R12', 'violations: payout without recorded arrival', '=', 0, COUNT(*)
FROM payout p JOIN booking b ON b.booking_id = p.booking_id WHERE b.arrival_at IS NULL;
INSERT INTO test_result SELECT 'T34', 'R12', 'violations: payout <> host payable balance before payout', '=', 0, COUNT(*)
FROM payout p JOIN ledger_txn pt ON pt.txn_id = p.txn_id
WHERE p.amount_cents <> COALESCE((SELECT -SUM(e.signed_cents) FROM ledger_entry e
                         JOIN ledger_txn t     ON t.txn_id = e.txn_id
                         JOIN ledger_account a ON a.account_id = e.account_id
                         WHERE t.booking_id = p.booking_id
                           AND (t.posted_at < pt.posted_at OR (t.posted_at=pt.posted_at AND t.txn_id<pt.txn_id))
                           AND a.account_kind = 'host_payable'),0);
INSERT INTO test_result SELECT 'T35', 'R12', 'booking 1: payout (cents)', '=', 19400, amount_cents
FROM payout WHERE booking_id = 1;

-- ---------------------------------------------------------------------
-- R13 Refund after payout and recovery (booking 1), two refunds (booking 2)
-- ---------------------------------------------------------------------
-- Balances BEFORE the recovery event of 2026-03-27 09:00.
INSERT INTO test_result SELECT 'T36', 'R13', 'booking 1 before recovery: host receivable (cents)', '=', 9700, SUM(e.signed_cents)
FROM ledger_entry e JOIN ledger_txn t ON t.txn_id = e.txn_id
JOIN ledger_account a ON a.account_id = e.account_id
WHERE t.booking_id = 1 AND t.posted_at < '2026-03-27 09:00:00' AND a.account_kind = 'host_receivable';
INSERT INTO test_result SELECT 'T37', 'R13', 'booking 1 before recovery: platform cash (cents)', '=', -8200, SUM(e.signed_cents)
FROM ledger_entry e JOIN ledger_txn t ON t.txn_id = e.txn_id
JOIN ledger_account a ON a.account_id = e.account_id
WHERE t.booking_id = 1 AND t.posted_at < '2026-03-27 09:00:00' AND a.account_kind = 'platform_cash';
INSERT INTO test_result SELECT 'T38', 'R13', 'booking 1: platform fee revenue after refund (cents)', '=', 1500, fee_revenue_cents
FROM v_booking_settlement WHERE booking_id = 1;
INSERT INTO test_result SELECT 'T39', 'R13', 'booking 1: host entitlement after refund (cents)', '=', 9700, host_entitlement_cents
FROM v_booking_settlement WHERE booking_id = 1;
INSERT INTO test_result SELECT 'T40', 'R13', 'booking 1: guest net paid (cents)', '=', 11200, guest_net_paid_cents
FROM v_booking_settlement WHERE booking_id = 1;
-- Balances AFTER recovery: cash 15, receivable 0, original payout still visible.
INSERT INTO test_result SELECT 'T41', 'R13', 'booking 1 after recovery: platform cash (cents)', '=', 1500, platform_cash_cents
FROM v_booking_settlement WHERE booking_id = 1;
INSERT INTO test_result SELECT 'T42', 'R13', 'booking 1 after recovery: host receivable (cents)', '=', 0, host_receivable_open_cents
FROM v_booking_settlement WHERE booking_id = 1;
INSERT INTO test_result SELECT 'T43', 'R13', 'booking 1 after recovery: original payout still recorded', '=', 19400, host_paid_out_cents
FROM v_booking_settlement WHERE booking_id = 1;
-- Booking 2: two refunds of EUR 56 end in the same balances.
INSERT INTO test_result SELECT 'T44', 'R13', 'booking 2: naive payout x refund join (wrong on purpose)', '=', 38800, SUM(po.amount_cents)
FROM payout po JOIN payment r ON r.booking_id = po.booking_id AND r.charge_txn_id IS NOT NULL
WHERE po.booking_id = 2;
INSERT INTO test_result SELECT 'T45', 'R13', 'booking 2: payout counted once in reconciliation view', '=', 19400, paid_out_cents
FROM v_refund_reconciliation WHERE booking_id = 2;
INSERT INTO test_result SELECT 'T46', 'R13', 'booking 2: number of refunds', '=', 2, refund_count
FROM v_refund_reconciliation WHERE booking_id = 2;
INSERT INTO test_result SELECT 'T47', 'R13', 'booking 2: host receivable after two refunds (cents)', '=', 9700, host_receivable_open_cents
FROM v_refund_reconciliation WHERE booking_id = 2;
INSERT INTO test_result SELECT 'T48', 'R13', 'booking 2: platform fee revenue (cents)', '=', 1500, fee_revenue_cents
FROM v_refund_reconciliation WHERE booking_id = 2;
INSERT INTO test_result SELECT 'T49', 'R13', 'booking 2: platform cash until recovery (cents)', '=', -8200, platform_cash_cents
FROM v_refund_reconciliation WHERE booking_id = 2;
INSERT INTO test_result SELECT 'T50', 'R13', 'violations: refunds of a booking exceed its charge', '=', 0, COUNT(*)
FROM v_refund_reconciliation WHERE refunded_cents > charged_cents;
INSERT INTO test_result SELECT 'T51', 'R13', 'violations: refund to another card than the charge', '=', 0, COUNT(*)
FROM payment r JOIN payment c ON c.txn_id = r.charge_txn_id
WHERE r.card_token <> c.card_token OR c.charge_txn_id IS NOT NULL;
INSERT INTO test_result SELECT 'T52', 'R13', 'violations: reconciliation view not matched to ledger', '=', 0, COUNT(*)
FROM v_refund_reconciliation WHERE ledger_check <> 'matched';

-- ---------------------------------------------------------------------
-- R14 Ledger integrity
-- ---------------------------------------------------------------------
INSERT INTO test_result SELECT 'T53', 'R14', 'violations: event with < 2 lines or nonzero sum', '=', 0,
(SELECT COUNT(*) FROM (SELECT txn_id FROM ledger_entry GROUP BY txn_id
                       HAVING SUM(signed_cents) <> 0 OR COUNT(*) < 2) x)
+ (SELECT COUNT(*) FROM ledger_txn t WHERE NOT EXISTS (SELECT 1 FROM ledger_entry e WHERE e.txn_id = t.txn_id));
-- T54/T55 reconcile the processor records (source of truth) to the ledger
-- per event: a charge must debit platform cash by exactly its amount, a
-- refund and a payout must credit it by exactly their amount. A missing
-- cash line counts as 0 and therefore as a violation.
INSERT INTO test_result SELECT 'T54', 'R14', 'violations: payment amount <> its signed cash ledger line', '=', 0, COUNT(*)
FROM payment p
WHERE COALESCE((SELECT SUM(e.signed_cents) FROM ledger_entry e
                JOIN ledger_account a ON a.account_id = e.account_id
                WHERE e.txn_id = p.txn_id AND a.account_kind = 'platform_cash'), 0)
   <> CASE WHEN p.charge_txn_id IS NULL THEN p.amount_cents ELSE -p.amount_cents END;
INSERT INTO test_result SELECT 'T55', 'R14', 'violations: payout amount <> its signed cash ledger line', '=', 0, COUNT(*)
FROM payout p
WHERE COALESCE((SELECT SUM(e.signed_cents) FROM ledger_entry e
                JOIN ledger_account a ON a.account_id = e.account_id
                WHERE e.txn_id = p.txn_id AND a.account_kind = 'platform_cash'), 0)
   <> -p.amount_cents;
INSERT INTO test_result SELECT 'T56', 'R14', 'violations: host account of another host used', '=', 0, COUNT(*)
FROM ledger_entry e
JOIN ledger_account a ON a.account_id = e.account_id
JOIN ledger_txn t     ON t.txn_id = e.txn_id
JOIN booking b        ON b.booking_id = t.booking_id
JOIN listing l        ON l.listing_id = b.listing_id
WHERE a.host_id IS NOT NULL AND a.host_id <> l.host_id;
INSERT INTO test_result SELECT 'T57', 'R14', 'violations: event kind does not match payment/payout row', '=', 0,
(SELECT COUNT(*) FROM payment p JOIN ledger_txn t ON t.txn_id = p.txn_id
 WHERE (p.charge_txn_id IS NULL AND t.kind <> 'charge') OR (p.charge_txn_id IS NOT NULL AND t.kind <> 'refund'))
+ (SELECT COUNT(*) FROM payout p JOIN ledger_txn t ON t.txn_id = p.txn_id WHERE t.kind <> 'payout')
+ (SELECT COUNT(*) FROM ledger_txn t WHERE t.kind IN ('charge', 'refund')
   AND NOT EXISTS (SELECT 1 FROM payment p WHERE p.txn_id = t.txn_id))
+ (SELECT COUNT(*) FROM ledger_txn t WHERE t.kind = 'payout'
   AND NOT EXISTS (SELECT 1 FROM payout p WHERE p.txn_id = t.txn_id));
-- T72: every money-moving event touches platform cash in the right direction:
--      charge and recovery bring cash in (> 0), refund and payout pay it out (< 0).
INSERT INTO test_result SELECT 'T72', 'R14', 'violations: event without a correctly signed cash line', '=', 0, COUNT(*)
FROM ledger_txn t
WHERE t.kind IN ('charge', 'refund', 'payout', 'recovery')
  AND NOT (CASE WHEN t.kind IN ('charge', 'recovery') THEN 1 ELSE -1 END
           * COALESCE((SELECT SUM(e.signed_cents) FROM ledger_entry e
                       JOIN ledger_account a ON a.account_id = e.account_id
                       WHERE e.txn_id = t.txn_id AND a.account_kind = 'platform_cash'), 0) > 0);
-- T75: every booking is charged exactly once (enforced at write time only by
--      the optional extras; detected here on every DBMS).
INSERT INTO test_result SELECT 'T75', 'R11', 'violations: booking without exactly one card charge', '=', 0, COUNT(*)
FROM booking b
WHERE (SELECT COUNT(*) FROM payment p WHERE p.booking_id = b.booking_id AND p.charge_txn_id IS NULL) <> 1;
-- T58: replaying an existing event (same key) through the guarded insert
--      used by the posting workflow adds nothing (idempotency).
INSERT INTO ledger_txn (txn_id, booking_id, event_key, kind, posted_at, currency)
SELECT 9001, 1, 'B0001-charge', 'charge', '2026-03-01 10:00:05', 'EUR'
WHERE NOT EXISTS (SELECT 1 FROM ledger_txn WHERE event_key = 'B0001-charge');
INSERT INTO test_result SELECT 'T58', 'R14', 'replayed event B0001-charge stored once', '=', 1, COUNT(*)
FROM ledger_txn WHERE event_key = 'B0001-charge';

-- ---------------------------------------------------------------------
-- R15 Reviews after departure, between the two participants
-- ---------------------------------------------------------------------
INSERT INTO test_result SELECT 'T59', 'R15', 'violations: review not on a completed stay or before departure', '=', 0, COUNT(*)
FROM review r JOIN booking b ON b.booking_id = r.booking_id
WHERE b.state <> 'completed' OR r.written_at < b.departure_at;
INSERT INTO test_result SELECT 'T60', 'R15', 'violations: author/subject are not guest and host of the stay', '=', 0, COUNT(*)
FROM review r
JOIN booking b ON b.booking_id = r.booking_id
JOIN listing l ON l.listing_id = b.listing_id
WHERE NOT ((r.author_id = b.guest_id AND r.subject_id = l.host_id)
        OR (r.author_id = l.host_id AND r.subject_id = b.guest_id));

-- ---------------------------------------------------------------------
-- R16 Reports, occupancy and the data mart
-- ---------------------------------------------------------------------
-- T61-T63: occupancy of listing 1 for 16-19 March: 2 occupied of 4 offered
--          dates = 50 %, although 17 March carries two price plans.
INSERT INTO test_result SELECT 'T61', 'R16', 'listing 1, 16-19 March: offer rows (two plans on 17th)', '=', 5, COUNT(*)
FROM nightly_offer WHERE listing_id = 1 AND stay_date BETWEEN '2026-03-16' AND '2026-03-19';
INSERT INTO test_result SELECT 'T62', 'R16', 'listing 1, 16-19 March: distinct offered dates', '=', 4, COUNT(DISTINCT stay_date)
FROM nightly_offer WHERE listing_id = 1 AND stay_date BETWEEN '2026-03-16' AND '2026-03-19';
INSERT INTO test_result SELECT 'T63', 'R16', 'listing 1, 16-19 March: occupancy percent', '=', 50,
ROUND(100.0 * (SELECT COUNT(*) FROM booked_night n JOIN booking b ON b.booking_id = n.booking_id
               WHERE b.state = 'completed' AND n.listing_id = 1
                 AND n.stay_date BETWEEN '2026-03-16' AND '2026-03-19')
      / (SELECT COUNT(DISTINCT stay_date) FROM nightly_offer
         WHERE listing_id = 1 AND stay_date BETWEEN '2026-03-16' AND '2026-03-19'), 2);
-- T64: the settlement report against the processor records, booking by
--      booking (independent source: payment and payout, not the ledger).
INSERT INTO test_result SELECT 'T64', 'R16', 'violations: settlement view <> payment and payout records', '=', 0, COUNT(*)
FROM booking b
LEFT JOIN v_booking_settlement s ON s.booking_id = b.booking_id
WHERE COALESCE(s.guest_charged_cents, 0)
      <> COALESCE((SELECT SUM(p.amount_cents) FROM payment p
                   WHERE p.booking_id = b.booking_id AND p.charge_txn_id IS NULL), 0)
   OR COALESCE(s.guest_refunded_cents, 0)
      <> COALESCE((SELECT SUM(p.amount_cents) FROM payment p
                   WHERE p.booking_id = b.booking_id AND p.charge_txn_id IS NOT NULL), 0)
   OR COALESCE(s.host_paid_out_cents, 0)
      <> COALESCE((SELECT SUM(po.amount_cents) FROM payout po WHERE po.booking_id = b.booking_id), 0);
INSERT INTO test_result SELECT 'T65', 'R16', 'fee revenue: monthly view total = ledger total (cents)', '=',
(SELECT -SUM(e.signed_cents) FROM ledger_entry e JOIN ledger_account a ON a.account_id = e.account_id
 WHERE a.account_kind = 'fee_revenue'),
(SELECT SUM(net_fee_revenue_cents) FROM v_platform_fee_revenue);
INSERT INTO test_result SELECT 'T66', 'R16', 'host income view: entitlement total = settlement total', '=',
(SELECT SUM(host_entitlement_cents) FROM v_booking_settlement),
(SELECT SUM(entitlement_cents) FROM v_host_income);
INSERT INTO test_result SELECT 'T67', 'R16', 'mart: fact_night rows = booked_night rows', '=',
(SELECT COUNT(*) FROM booked_night), (SELECT COUNT(*) FROM mart_fact_night);
INSERT INTO test_result SELECT 'T68', 'R16', 'mart: fact_ledger_line sums to zero', '=', 0, SUM(signed_cents)
FROM mart_fact_ledger_line;
INSERT INTO test_result SELECT 'T69', 'R16', 'mart: every fact night joins all three dimensions', '=',
(SELECT COUNT(*) FROM booked_night),
(SELECT COUNT(*) FROM mart_fact_night f
 JOIN mart_dim_date d    ON d.date_key = f.date_key
 JOIN mart_dim_listing l ON l.listing_id = f.listing_id
 JOIN mart_dim_guest g   ON g.guest_id = f.guest_id);
INSERT INTO test_result SELECT 'T70', 'R16', 'v_occupancy: listing 1, March 2026 occupancy percent', '=', 19.4, occupancy_pct
FROM v_occupancy WHERE listing_id = 1 AND stay_month = '2026-03';

-- ---------------------------------------------------------------------
-- Additional generalized accounting checks (R11/R13/R14). These detect
-- invalid committed states; they are not a substitute for writer protocol.
-- ---------------------------------------------------------------------
INSERT INTO test_result SELECT 'T76', 'R11', 'violations: host fee event count inconsistent with fee amount', '=', 0, COUNT(*)
FROM (
    SELECT n.booking_id, SUM(ROUND(CAST(n.agreed_cents AS DECIMAL(18,0)) * f.host_bps / 10000.0,0)) AS host_fee
    FROM booked_night n JOIN booking b ON b.booking_id=n.booking_id
    JOIN fee_schedule f ON f.schedule_id=b.schedule_id GROUP BY n.booking_id
) x WHERE (SELECT COUNT(*) FROM ledger_txn t WHERE t.booking_id=x.booking_id AND t.kind='host_fee')
    <> CASE WHEN x.host_fee > 0 THEN 1 ELSE 0 END;

INSERT INTO test_result SELECT 'T77', 'R11', 'violations: host fee event has incorrect accounts or allocation', '=', 0, COUNT(*)
FROM (
    SELECT n.booking_id, SUM(ROUND(CAST(n.agreed_cents AS DECIMAL(18,0)) * f.host_bps / 10000.0,0)) AS fee
    FROM booked_night n JOIN booking b ON b.booking_id=n.booking_id
    JOIN fee_schedule f ON f.schedule_id=b.schedule_id GROUP BY n.booking_id
) x JOIN ledger_txn t ON t.booking_id=x.booking_id AND t.kind='host_fee'
WHERE COALESCE((SELECT SUM(e.signed_cents) FROM ledger_entry e JOIN ledger_account a ON a.account_id=e.account_id
                WHERE e.txn_id=t.txn_id AND a.account_kind='host_payable'),0) <> x.fee
   OR COALESCE((SELECT SUM(e.signed_cents) FROM ledger_entry e JOIN ledger_account a ON a.account_id=e.account_id
                WHERE e.txn_id=t.txn_id AND a.account_kind='fee_revenue'),0) <> -x.fee
   OR (SELECT COUNT(*) FROM ledger_entry e WHERE e.txn_id=t.txn_id) <> 2;

INSERT INTO test_result SELECT 'T78', 'R11', 'violations: charge event has incorrect room/fee allocation or line count', '=', 0, COUNT(*)
FROM (
    SELECT n.booking_id,SUM(n.agreed_cents) AS room,
           SUM(ROUND(CAST(n.agreed_cents AS DECIMAL(18,0)) * f.guest_bps / 10000.0,0)) AS fee
    FROM booked_night n JOIN booking b ON b.booking_id=n.booking_id
    JOIN fee_schedule f ON f.schedule_id=b.schedule_id GROUP BY n.booking_id
) x JOIN ledger_txn t ON t.booking_id=x.booking_id AND t.kind='charge'
WHERE COALESCE((SELECT SUM(e.signed_cents) FROM ledger_entry e JOIN ledger_account a ON a.account_id=e.account_id
                WHERE e.txn_id=t.txn_id AND a.account_kind='host_payable'),0) <> -x.room
   OR COALESCE((SELECT SUM(e.signed_cents) FROM ledger_entry e JOIN ledger_account a ON a.account_id=e.account_id
                WHERE e.txn_id=t.txn_id AND a.account_kind='fee_revenue'),0) <> -x.fee
   OR (SELECT COUNT(*) FROM ledger_entry e WHERE e.txn_id=t.txn_id) <> 2+CASE WHEN x.fee>0 THEN 1 ELSE 0 END;

INSERT INTO test_result SELECT 'T79', 'R13', 'violations: full refund retains platform fee or host entitlement', '=', 0, COUNT(*)
FROM v_booking_settlement
WHERE guest_charged_cents>0 AND guest_refunded_cents=guest_charged_cents
  AND (fee_revenue_cents<>0 OR host_entitlement_cents<>0);

INSERT INTO test_result SELECT 'T80', 'R13', 'violations: negative payable or receivable', '=', 0, COUNT(*)
FROM v_booking_settlement WHERE host_payable_open_cents<0 OR host_receivable_open_cents<0;

-- Recorded ordering convention: first compare posting timestamp, then txn_id
-- if timestamps tie. This is a declared deterministic ordering, not wall-clock causality.
INSERT INTO test_result SELECT 'T81', 'R13', 'violations: refund host account contradicts payout order', '=', 0, COUNT(*)
FROM ledger_entry e JOIN ledger_account a ON a.account_id=e.account_id
JOIN ledger_txn t ON t.txn_id=e.txn_id
WHERE t.kind='refund' AND (
    (a.account_kind='host_payable' AND EXISTS (SELECT 1 FROM payout p JOIN ledger_txn pt ON pt.txn_id=p.txn_id
        WHERE p.booking_id=t.booking_id AND (pt.posted_at<t.posted_at OR (pt.posted_at=t.posted_at AND pt.txn_id<t.txn_id))))
 OR (a.account_kind='host_receivable' AND NOT EXISTS (SELECT 1 FROM payout p JOIN ledger_txn pt ON pt.txn_id=p.txn_id
        WHERE p.booking_id=t.booking_id AND (pt.posted_at<t.posted_at OR (pt.posted_at=t.posted_at AND pt.txn_id<t.txn_id)))));

INSERT INTO test_result SELECT 'T82', 'R13', 'violations: refund/recovery account type or sign invalid', '=', 0, COUNT(*)
FROM ledger_entry e JOIN ledger_account a ON a.account_id=e.account_id JOIN ledger_txn t ON t.txn_id=e.txn_id
WHERE (t.kind='refund' AND NOT ((a.account_kind='platform_cash' AND e.signed_cents<0)
   OR (a.account_kind IN ('fee_revenue','host_payable','host_receivable') AND e.signed_cents>0)))
   OR (t.kind='recovery' AND NOT ((a.account_kind='platform_cash' AND e.signed_cents>0)
   OR (a.account_kind='host_receivable' AND e.signed_cents<0)));

-- R13: infer the guest fee from gross and the remaining original fee cap.
-- Uncapped potential guest share = gross - nearest room inverse. For any
-- valid reversal, the capped guest share is min(potential, remaining guest fee).
-- Prefix sums of potential (nonnegative) give cumulative guest reversal
-- capped at the original fee; consecutive differences give each event's share.
-- Check the forward rounded/capped amount to reject gaps in gross values.
-- Round host fees on reconstructed room, cap their prefix sums similarly.
-- The final full reversal absorbs all residuals; T79 checks total residual.
-- Fee entries share one account: only their combined amount is identifiable.
INSERT INTO test_result SELECT 'T83', 'R13', 'violations: nonfinal refund gross, proportional fees or component cap', '=', 0, COUNT(*)
FROM (
    SELECT z.*,
           SUM(z.room_part) OVER (PARTITION BY z.charge_txn_id ORDER BY z.posted_at,z.txn_id
               ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS cumulative_room,
           SUM(z.nominal_host) OVER (PARTITION BY z.charge_txn_id ORDER BY z.posted_at,z.txn_id
               ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS cumulative_nominal_host
    FROM (
        SELECT y.*,
               y.gross-y.guest_part AS room_part,
               ROUND(CAST(y.gross-y.guest_part AS DECIMAL(18,0))*y.guest_bps/10000.0,0) AS nominal_guest,
               ROUND(CAST(y.gross-y.guest_part AS DECIMAL(18,0))*y.host_bps/10000.0,0) AS nominal_host
        FROM (
            SELECT x.*,
                   (CASE WHEN x.cumulative_potential>x.original_guest_fee THEN x.original_guest_fee ELSE x.cumulative_potential END)
                   -(CASE WHEN x.cumulative_potential-x.potential_guest>x.original_guest_fee THEN x.original_guest_fee ELSE x.cumulative_potential-x.potential_guest END) AS guest_part,
                   (CASE WHEN x.cumulative_potential-x.potential_guest>=x.original_guest_fee THEN 0
                         ELSE x.original_guest_fee-x.cumulative_potential+x.potential_guest END) AS remaining_guest
            FROM (
                SELECT p.*,
                       SUM(p.potential_guest) OVER (PARTITION BY p.charge_txn_id ORDER BY p.posted_at,p.txn_id
                           ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS cumulative_potential
                FROM (
                    SELECT p.txn_id,p.booking_id,p.charge_txn_id,t.posted_at,
                           p.amount_cents AS gross,p.charge_amount_cents AS original_charge,
                           f.guest_bps,f.host_bps,orig.original_room,orig.original_guest_fee,orig.original_host_fee,
                           p.amount_cents-ROUND(CAST(p.amount_cents AS DECIMAL(18,6))*10000.0/(10000+f.guest_bps),0) AS potential_guest,
                           SUM(p.amount_cents) OVER (PARTITION BY p.charge_txn_id ORDER BY t.posted_at,t.txn_id
                               ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS cumulative_cash
                    FROM payment p JOIN ledger_txn t ON t.txn_id=p.txn_id
                    JOIN booking b ON b.booking_id=p.booking_id
                    JOIN fee_schedule f ON f.schedule_id=b.schedule_id
                    JOIN (
                        SELECT n.booking_id,SUM(n.agreed_cents) AS original_room,
                               SUM(ROUND(CAST(n.agreed_cents AS DECIMAL(18,0))*s.guest_bps/10000.0,0)) AS original_guest_fee,
                               SUM(ROUND(CAST(n.agreed_cents AS DECIMAL(18,0))*s.host_bps/10000.0,0)) AS original_host_fee
                        FROM booked_night n JOIN booking b0 ON b0.booking_id=n.booking_id
                        JOIN fee_schedule s ON s.schedule_id=b0.schedule_id GROUP BY n.booking_id
                    ) orig ON orig.booking_id=p.booking_id
                    WHERE p.charge_txn_id IS NOT NULL
                ) p
            ) x
        ) y
    ) z
) r
WHERE r.cumulative_cash<r.original_charge AND (
    r.room_part<=0 OR r.cumulative_room>=r.original_room
    OR r.guest_part<>(CASE WHEN r.nominal_guest>r.remaining_guest THEN r.remaining_guest ELSE r.nominal_guest END)
    OR COALESCE((SELECT SUM(e.signed_cents) FROM ledger_entry e JOIN ledger_account a ON a.account_id=e.account_id
                 WHERE e.txn_id=r.txn_id AND a.account_kind='fee_revenue'),0)
       <> r.guest_part
           +(CASE WHEN r.cumulative_nominal_host>r.original_host_fee THEN r.original_host_fee ELSE r.cumulative_nominal_host END)
           -(CASE WHEN r.cumulative_nominal_host-r.nominal_host>r.original_host_fee THEN r.original_host_fee ELSE r.cumulative_nominal_host-r.nominal_host END));

-- R12/R14: precise payout shape. Detection, not a seal against later INSERT.
INSERT INTO test_result SELECT 'T84', 'R12', 'violations: payout does not have exact cash and host payable lines', '=', 0, COUNT(*)
FROM payout p JOIN booking b ON b.booking_id=p.booking_id JOIN listing l ON l.listing_id=b.listing_id
WHERE (SELECT COUNT(*) FROM ledger_entry e WHERE e.txn_id=p.txn_id)<>2
   OR (SELECT COUNT(*) FROM ledger_entry e JOIN ledger_account a ON a.account_id=e.account_id
       WHERE e.txn_id=p.txn_id AND a.account_kind='platform_cash' AND e.signed_cents=-p.amount_cents)<>1
   OR (SELECT COUNT(*) FROM ledger_entry e JOIN ledger_account a ON a.account_id=e.account_id
       WHERE e.txn_id=p.txn_id AND a.account_kind='host_payable' AND a.host_id=l.host_id
         AND e.signed_cents=p.amount_cents)<>1;

-- R13: aggregate at event grain before checking chronological balances.
INSERT INTO test_result SELECT 'T85', 'R13', 'violations: negative payable or receivable at an event boundary', '=', 0, COUNT(*)
FROM (
    SELECT t.booking_id,t.txn_id,
           SUM(-SUM(CASE WHEN a.account_kind='host_payable' THEN e.signed_cents ELSE 0 END))
               OVER (PARTITION BY t.booking_id ORDER BY t.posted_at,t.txn_id ROWS UNBOUNDED PRECEDING) AS payable,
           SUM(SUM(CASE WHEN a.account_kind='host_receivable' THEN e.signed_cents ELSE 0 END))
               OVER (PARTITION BY t.booking_id ORDER BY t.posted_at,t.txn_id ROWS UNBOUNDED PRECEDING) AS receivable
    FROM ledger_txn t JOIN ledger_entry e ON e.txn_id=t.txn_id
    JOIN ledger_account a ON a.account_id=e.account_id
    GROUP BY t.booking_id,t.txn_id,t.posted_at
) x WHERE x.payable<0 OR x.receivable<0;

-- R8: plans are chosen per night; minimum stay refers to the WHOLE booking.
INSERT INTO test_result SELECT 'T86', 'R8', 'violations: selected rate plan minimum exceeds the whole stay', '=', 0, COUNT(*)
FROM booking b WHERE EXISTS (
    SELECT 1 FROM booked_night n JOIN rate_plan p ON p.plan_id=n.plan_id
    WHERE n.booking_id=b.booking_id AND p.min_nights>(SELECT COUNT(*) FROM booked_night x WHERE x.booking_id=b.booking_id));

-- R8/R11: chronology is recorded business time, not wall-clock causality.
INSERT INTO test_result SELECT 'T87', 'R11', 'violations: event or arrival precedes booking or required charge', '=', 0,
    (SELECT COUNT(*) FROM ledger_txn t JOIN booking b ON b.booking_id=t.booking_id
       WHERE t.posted_at<b.booked_at OR (t.kind<>'charge' AND NOT EXISTS (
           SELECT 1 FROM payment p JOIN ledger_txn ct ON ct.txn_id=p.txn_id
           WHERE p.booking_id=b.booking_id AND p.charge_txn_id IS NULL
             AND (ct.posted_at<t.posted_at OR (ct.posted_at=t.posted_at AND ct.txn_id<t.txn_id)))))
    +(SELECT COUNT(*) FROM booking b WHERE b.arrival_at IS NOT NULL AND (
           b.arrival_at<b.booked_at OR SUBSTR(CAST(b.arrival_at AS CHAR(19)),1,10)<CAST(b.check_in AS CHAR(10))));

-- ---------------------------------------------------------------------
-- Report
-- ---------------------------------------------------------------------
SELECT test_id, req, check_name, op, expected, actual,
       CASE WHEN (op = '='  AND actual = expected)
              OR (op = '>=' AND actual >= expected) THEN 'PASS' ELSE 'FAIL' END AS outcome
FROM test_result
ORDER BY test_id;

SELECT COUNT(*) AS assertions,
       SUM(CASE WHEN (op = '='  AND actual = expected)
                  OR (op = '>=' AND actual >= expected) THEN 1 ELSE 0 END) AS passed,
       SUM(CASE WHEN (op = '='  AND actual = expected)
                  OR (op = '>=' AND actual >= expected) THEN 0 ELSE 1 END) AS failed
FROM test_result;

DROP TABLE test_result;
