-- =====================================================================
-- Booking Ledger - tests_time_sqlite.sql (SQLite only)
-- Project: Booking Ledger (educational prototype)
-- Same checks (T71, T73, T74) as tests_time_standard.sql; SQLite has no INTERVAL type
-- and uses datetime() / date() modifiers instead. Expected: three PASS rows.
-- =====================================================================
SELECT 'T71' AS test_id, 'R12' AS req,
       'violations: payout earlier than arrival + 24 h' AS check_name,
       '=' AS op, 0 AS expected, COUNT(*) AS actual,
       CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END AS outcome
FROM payout p
JOIN ledger_txn t ON t.txn_id = p.txn_id
JOIN booking b    ON b.booking_id = p.booking_id
WHERE t.posted_at < datetime(b.arrival_at, '+24 hours');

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
       'violations: calendar gap or booking span outside the calendar' AS check_name,
       '=' AS op, 0 AS expected,
       (SELECT COUNT(*) FROM calendar_day d
        WHERE d.stay_date < (SELECT MAX(stay_date) FROM calendar_day)
          AND NOT EXISTS (SELECT 1 FROM calendar_day x
                          WHERE x.stay_date = date(d.stay_date, '+1 day')))
     + (SELECT COUNT(*) FROM booking b
        WHERE b.check_in < (SELECT MIN(stay_date) FROM calendar_day)
           OR b.check_out > date((SELECT MAX(stay_date) FROM calendar_day), '+1 day')) AS actual,
       CASE WHEN (SELECT COUNT(*) FROM calendar_day d
                  WHERE d.stay_date < (SELECT MAX(stay_date) FROM calendar_day)
                    AND NOT EXISTS (SELECT 1 FROM calendar_day x
                                    WHERE x.stay_date = date(d.stay_date, '+1 day')))
               + (SELECT COUNT(*) FROM booking b
                  WHERE b.check_in < (SELECT MIN(stay_date) FROM calendar_day)
                     OR b.check_out > date((SELECT MAX(stay_date) FROM calendar_day), '+1 day')) = 0
            THEN 'PASS' ELSE 'FAIL' END AS outcome;
