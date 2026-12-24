-- Booking Ledger - install_sqlite.sql (sqlite3 shell script)
-- Project: Booking Ledger (educational prototype)
-- Usage (run from the 02-Development folder):
--   sqlite3 booking_ledger.db < sql/install_sqlite.sql
.bail on
.read sql/optional/preamble_sqlite.sql
.read sql/schema.sql
.read sql/seed.sql
.read sql/views.sql
SELECT 'installed' AS status, COUNT(*) AS tables FROM sqlite_master
WHERE type = 'table';
