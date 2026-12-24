-- =====================================================================
-- Booking Ledger - tests_time_standard.sql (PostgreSQL, MySQL, MariaDB)
-- Project: Booking Ledger (educational prototype)
-- R12: a payout is posted no earlier than 24 hours after the recorded
-- arrival (T71); T73 and T74 check the date span of every booking. Date and
-- interval arithmetic is the one place where SQL dialects
-- differ, so this check is kept apart from tests.sql. The SQLite
-- version is tests_time_sqlite.sql. Expected result: three PASS rows.
-- =====================================================================
SELECT 'T71' AS test_id, 'R12' AS req,
       'violations: payout earlier than arrival + 24 h' AS check_name,
       '=' AS op, 0 AS expected, COUNT(*) AS actual,
       CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END AS outcome
FROM payout p
JOIN ledger_txn t ON t.txn_id = p.txn_id
JOIN booking b    ON b.booking_id = p.booking_id
WHERE t.posted_at < b.arrival_at + INTERVAL '24' HOUR;

-- R8: the last booked night is the day before check_out.
SELECT 'T73' AS test_id, 'R8' AS req,
       'violations: last booked night is not check_out - 1 day' AS check_name,
       '=' AS op, 0 AS expected, COUNT(*) AS actual,
       CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END AS outcome
FROM booking b
WHERE (SELECT MAX(n.stay_date) FROM booked_night n WHERE n.booking_id = b.booking_id)
      + INTERVAL '1' DAY <> b.check_out
   OR NOT EXISTS (SELECT 1 FROM booked_night n WHERE n.booking_id = b.booking_id);

-- R8: calendar_day has no gaps and covers every booking span.
SELECT 'T74' AS test_id, 'R8' AS req,
       'violations: calendar gap or booking span outside the calendar' AS check_name,
       '=' AS op, 0 AS expected,
       (SELECT COUNT(*) FROM calendar_day d
        WHERE d.stay_date < (SELECT MAX(stay_date) FROM calendar_day)
          AND NOT EXISTS (SELECT 1 FROM calendar_day x
                          WHERE x.stay_date = d.stay_date + INTERVAL '1' DAY))
     + (SELECT COUNT(*) FROM booking b
        WHERE b.check_in < (SELECT MIN(stay_date) FROM calendar_day)
           OR b.check_out > (SELECT MAX(stay_date) FROM calendar_day) + INTERVAL '1' DAY) AS actual,
       CASE WHEN (SELECT COUNT(*) FROM calendar_day d
                  WHERE d.stay_date < (SELECT MAX(stay_date) FROM calendar_day)
                    AND NOT EXISTS (SELECT 1 FROM calendar_day x
                                    WHERE x.stay_date = d.stay_date + INTERVAL '1' DAY))
               + (SELECT COUNT(*) FROM booking b
                  WHERE b.check_in < (SELECT MIN(stay_date) FROM calendar_day)
                     OR b.check_out > (SELECT MAX(stay_date) FROM calendar_day) + INTERVAL '1' DAY) = 0
            THEN 'PASS' ELSE 'FAIL' END AS outcome;
