-- =====================================================================
-- Booking Ledger - tests_time_sqlite.sql (SQLite only)
-- Project: Booking Ledger (educational prototype)
-- Same checks (T71, T73, T74) as tests_time_standard.sql; SQLite has no INTERVAL type
-- and uses datetime() / date() modifiers instead. Expected: three PASS rows.
-- =====================================================================
-- Canonical timestamps are UTC YYYY-MM-DD HH:MM:SS; +0 seconds normalizes
-- impossible days and hour 24. IS NOT catches failed parsing without UNKNOWN.
SELECT 'T71' AS test_id, 'R12' AS req,
       'violations: invalid timestamps or payout earlier than arrival + 24 h' AS check_name,
       '=' AS op, 0 AS expected, n AS actual,
       CASE WHEN n=0 THEN 'PASS' ELSE 'FAIL' END AS outcome
FROM (SELECT (SELECT COUNT(*) FROM payout p JOIN ledger_txn t ON t.txn_id=p.txn_id
        JOIN booking b ON b.booking_id=p.booking_id
        WHERE b.arrival_at IS NULL OR datetime(b.arrival_at,'+24 hours') IS NULL
           OR datetime(t.posted_at,'+0 seconds') IS NULL
           OR datetime(t.posted_at,'+0 seconds') < datetime(b.arrival_at,'+24 hours')) +
       (SELECT COUNT(*) FROM app_user WHERE (joined_at IS NOT datetime(joined_at, '+0 seconds'))) +
       (SELECT COUNT(*) FROM social_identity WHERE (linked_at IS NOT datetime(linked_at, '+0 seconds'))) +
       (SELECT COUNT(*) FROM rate_delegation WHERE (granted_at IS NOT datetime(granted_at, '+0 seconds'))) +
       (SELECT COUNT(*) FROM booking WHERE (booked_at IS NOT datetime(booked_at, '+0 seconds'))) +
       (SELECT COUNT(*) FROM booking WHERE arrival_at IS NOT NULL AND (arrival_at IS NOT datetime(arrival_at, '+0 seconds'))) +
       (SELECT COUNT(*) FROM booking WHERE departure_at IS NOT NULL AND (departure_at IS NOT datetime(departure_at, '+0 seconds'))) +
       (SELECT COUNT(*) FROM ledger_txn WHERE (posted_at IS NOT datetime(posted_at, '+0 seconds'))) +
       (SELECT COUNT(*) FROM review WHERE (written_at IS NOT datetime(written_at, '+0 seconds'))) AS n) x;

-- R8: the last booked night is the day before check_out.
SELECT 'T73' AS test_id, 'R8' AS req,
       'violations: last booked night is not check_out - 1 day' AS check_name,
       '=' AS op, 0 AS expected, COUNT(*) AS actual,
       CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END AS outcome
FROM booking b
WHERE (SELECT MAX(n.stay_date) FROM booked_night n WHERE n.booking_id = b.booking_id)
      <> date(b.check_out, '-1 day')
   OR NOT EXISTS (SELECT 1 FROM booked_night n WHERE n.booking_id = b.booking_id);

-- R8: calendar_day has no gaps and covers every booking span.
SELECT 'T74' AS test_id, 'R8' AS req,
       'violations: invalid date key, calendar gap or booking outside calendar' AS check_name,
       '=' AS op, 0 AS expected, n AS actual,
       CASE WHEN n=0 THEN 'PASS' ELSE 'FAIL' END AS outcome
FROM (SELECT (SELECT COUNT(*) FROM calendar_day d
        WHERE d.stay_date < (SELECT MAX(stay_date) FROM calendar_day)
          AND NOT EXISTS (SELECT 1 FROM calendar_day x WHERE x.stay_date=date(d.stay_date,'+1 day')))
     +(SELECT COUNT(*) FROM booking b WHERE b.check_in<(SELECT MIN(stay_date) FROM calendar_day)
          OR b.check_out>date((SELECT MAX(stay_date) FROM calendar_day),'+1 day'))
     + (SELECT COUNT(*) FROM calendar_day WHERE stay_date IS NOT date(stay_date,'+0 days')) +
       (SELECT COUNT(*) FROM nightly_offer WHERE stay_date IS NOT date(stay_date,'+0 days')) +
       (SELECT COUNT(*) FROM fee_schedule WHERE valid_from IS NOT date(valid_from,'+0 days')) +
       (SELECT COUNT(*) FROM booking WHERE check_in IS NOT date(check_in,'+0 days')) +
       (SELECT COUNT(*) FROM booking WHERE check_out IS NOT date(check_out,'+0 days')) +
       (SELECT COUNT(*) FROM booked_night WHERE stay_date IS NOT date(stay_date,'+0 days')) +
       (SELECT COUNT(*) FROM night_claim WHERE stay_date IS NOT date(stay_date,'+0 days')) AS n) x;
