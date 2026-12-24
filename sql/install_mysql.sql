-- Booking Ledger - install_mysql.sql (mysql / mariadb client script)
-- Project: Booking Ledger (educational prototype)
-- Usage (run from the repository root; "source" paths are relative
-- to the current directory):
--   mysql -u root booking_ledger < sql/install_mysql.sql
--   mariadb --abort-source-on-error -u root booking_ledger < sql/install_mysql.sql
SET time_zone = '+00:00';
source sql/schema.sql
source sql/seed.sql
source sql/views.sql
SELECT 'installed' AS status, COUNT(*) AS tables FROM information_schema.tables
WHERE table_schema = DATABASE() AND table_type = 'BASE TABLE';
SELECT 'reporting_views' AS status, COUNT(*) AS views FROM information_schema.views WHERE table_schema=DATABASE();
