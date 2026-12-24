-- Booking Ledger - test_mysql.sql (mysql / mariadb client script)
-- Project: Booking Ledger (educational prototype)
-- Usage (run from the repository root):
--   mysql -u root -t booking_ledger < sql/test_mysql.sql
--   mariadb --abort-source-on-error -u root -t booking_ledger < sql/test_mysql.sql
SET time_zone = '+00:00';
source sql/tests.sql
source sql/tests_time_standard.sql
