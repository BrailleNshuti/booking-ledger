-- Booking Ledger - test_sqlite.sql (sqlite3 shell script)
-- Project: Booking Ledger (educational prototype)
-- Usage (run from the 02-Development folder):
--   sqlite3 -header -column booking_ledger.db < sql/test_sqlite.sql
.read sql/optional/preamble_sqlite.sql
.read sql/tests.sql
.read sql/tests_time_sqlite.sql
