-- Booking Ledger - install_postgres.sql (psql client script)
-- Project: Booking Ledger (educational prototype)
-- Usage:  psql -d booking_ledger -f sql/install_postgres.sql
-- \ir includes files relative to this script, so any working directory works.
\set ON_ERROR_STOP on
\ir schema.sql
\ir seed.sql
\ir views.sql
SELECT 'installed' AS status, (SELECT COUNT(*) FROM information_schema.tables
        WHERE table_schema = 'public' AND table_type = 'BASE TABLE') AS tables;
