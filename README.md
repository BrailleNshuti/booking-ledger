# Booking Ledger

A portable relational database for short-stay rental bookings and financial reconciliation. It models inventory by night, delegated pricing, reservation claims, card charges, delayed host payouts, refunds, and recovery of funds after payout. It is an educational engineering project maintained by **BrailleNshuti**, developed with AI-assisted debugging and review; no production deployment or independent authorship of every line is claimed.

The data is entirely synthetic. No real payment processors, actual guests, private records, user credentials or university assessment documents are included.

## What it demonstrates

| Area | Implemented design |
| --- | --- |
| Booking inventory | One active claim per listing/night, with relational consistency for booking and pricing offers |
| Accounting | Signed integer-cent double-entry ledger; booking-level settlement and refund reconciliation |
| Reporting | Five operational views; five fact/dimension data-mart views |
| Portability | 24 core tables, explicit primary/foreign keys and named constraints; optional engine-specific safeguards |
| Verification | Deterministic synthetic seed, positive assertions, named rejection tests, row fingerprints, mutation testing and cross-engine view comparison |

The worked example charges EUR 224 for two EUR 100 nights, pays EUR 194 to the host, refunds EUR 112 after payout, recognizes EUR 97 host receivable, then recovers EUR 97 without erasing the original payout.

## Reproduce locally

**Use only a disposable database.** The test runner drops and recreates the named database (or SQLite database file). Do not point it at existing data. Python 3 and its standard library are enough for SQLite:

```bash
python tools/run_tests.py sqlite --db booking_ledger_demo.db
python tools/run_tests.py sqlite --extras --db booking_ledger_demo_extras.db
python tools/mutation_check.py
python tools/regression_check.py sqlite --db booking_ledger_regression.sqlite --extended
```

The optional hardening must be installed after the clean schema and **before** the seed; the runner does this automatically with `--extras`. For PostgreSQL, MySQL or MariaDB, start a disposable local server and install the matching command-line client. Run at repository root; PostgreSQL uses normal connection environment variables; never commit them.

```bash
python tools/run_tests.py postgres --extras --db booking_ledger_demo_pg
python tools/run_tests.py mysql --extras --db booking_ledger_demo_my --client "mysql -u root"
python tools/run_tests.py mariadb --extras --db booking_ledger_demo_ma --client "mariadb -u root"
```

If using the native installer wrappers instead of the runner, use an empty disposable database and run at the repository root. MariaDB requires its fail-fast source option; never use force mode.

```bash
mysql -u root booking_ledger_demo_my < sql/install_mysql.sql
mariadb --abort-source-on-error -u root booking_ledger_demo_ma < sql/install_mysql.sql
mariadb --abort-source-on-error -u root booking_ledger_demo_ma < sql/test_mysql.sql
psql -d booking_ledger_demo_pg -f sql/install_postgres.sql
sqlite3 booking_ledger_demo.db < sql/install_sqlite.sql
```

The native runner checks 111 assertions (108 core SQL plus 3 engine-specific time checks), rejects 29 portable core negative fixtures plus SQLite-specific integer-domain checks, and verifies unchanged row fingerprints after negative attempts with a lossless row transport and full SHA-256. The optional profile adds charge guards, immutable fee-schedule revisions and engine-specific rejection checks. This is a deterministic seeded validation suite, not a generic live-data auditor. See [VERIFICATION.md](VERIFICATION.md) for actual release-specific counts. To regenerate synthetic seed into a scratch file:

```bash
python tools/generate_seed.py > seed.generated.sql
```

Compare with `sql/seed.sql` ignoring platform line endings. On older Windows PowerShell, redirection can write UTF-16; use Python subprocess with byte output or an equivalent UTF-8 shell instead.

The repository includes a lightweight SQLite CI workflow for Linux and Windows (core, optional safeguards, mutation checks and bounded adversarial regressions). The server-engine suites remain explicit local verification commands, not hosted CI coverage.

## Repository layout

- `sql/schema.sql`: 24-table relational schema.
- `sql/seed.sql`: 2,919 deterministic, synthetic rows.
- `sql/views.sql`: operational settlement and data-mart reporting.
- `sql/tests*.sql`: positive/negative data checks and time predicates.
- `sql/optional/`: dialect-specific safeguards, setup and rejection checks.
- `tools/`: reproducible seed generation, native tests, mutation probes and view comparison.

## Reporting and time semantics

- **Reports require valid input.** Reporting views assume valid committed booking, accounting and claim data. The seeded checks and supported write protocol are not a generic live-data auditor: invalid data can produce occupancy above 100% (T23 detects missing active claims for non-cancelled bookings).
- **Inventory dates and UTC events are different.** Check-in through the night before checkout are reserved nights. The suite compares the calendar part of UTC arrival to check-in, checks arrival at or after booking, enforces departure after arrival, and tests payout eligibility from the recorded UTC arrival. Property time zones, checkout hours and late-arrival grace are not modeled. An arrival recorded after the reserved date range can pass the checks; no complete stay-time validation is claimed.

## Limits

This is a relational prototype, not a payment system or commercial booking service. The portable core accepts some invalid multi-step writes that the checks then detect. Optional hardening prevents the tested ordinary conflicting mutations and cap violations; it does not prevent administrative/schema changes, disabled constraints or direct guard-table tampering. SQLite requires immediate foreign keys enabled. All staged writes of a failed business operation must be rolled back, not silently retried or skipped. Booking claims protect the claimed listing/night, not every possible application workflow. The cooperating writer must begin a READ COMMITTED transaction, lock the booking row (no-op row UPDATE or SELECT ... FOR UPDATE) before reading balances, then write payout/refund/recovery and commit; in SQLite begin an IMMEDIATE transaction before reading. Roll back the complete staged event on any failure. These are bounded tested workflows, not a guarantee of fresh reads in PostgreSQL REPEATABLE READ or universal prevention. Added payout lines, invalid payout shape and historical negative balances are detected by the suite, not sealed against later INSERT. Optional fee revisions are append-only; create a new effective-dated row. The portable core detects incompatible retrospective fee edits rather than preventing all edits. Callers use canonical lower-case emails/stable keys (engine collation differs), never REPLACE on night_claim, and release claims through cancellation. Used pricing grants preserve history; withdrawal workflow is not modeled. SQLite dates/timestamps are checked for canonical storage; malformed keys/text fail the checks, not silently normalized. The signed 32-bit portable price domain does not make every computed gross charge representable. Separate guest/host reversal labels share one fee-revenue account; their combined amount is verifiable but separate labels are not stored. No safety, grade or production assurance is implied.
