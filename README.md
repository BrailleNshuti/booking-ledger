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
```

The optional hardening must be installed after the clean schema and **before** the seed; the runner does this automatically with `--extras`. For PostgreSQL, MySQL or MariaDB, start a disposable local server and install the matching command-line client. Run at repository root; PostgreSQL uses normal connection environment variables; never commit them.

```bash
python tools/run_tests.py postgres --extras --db booking_ledger_demo_pg
python tools/run_tests.py mysql --extras --db booking_ledger_demo_my --client "mysql -u root"
python tools/run_tests.py mariadb --extras --db booking_ledger_demo_ma --client "mariadb -u root"
```

The native runner checks 107 assertions (104 core SQL plus 3 engine-specific time checks), rejects 29 core negative fixtures, and verifies that row fingerprints are unchanged after negative tests. The optional profile adds a charge guard and engine-specific negative checks. Actual tested release counts are in [VERIFICATION.md](VERIFICATION.md). To regenerate synthetic seed into a scratch file:

```bash
python tools/generate_seed.py > seed.generated.sql
```

Compare with `sql/seed.sql` ignoring platform line endings. On older Windows PowerShell, redirection can write UTF-16; use Python subprocess with byte output or an equivalent UTF-8 shell instead.

## Repository layout

- `sql/schema.sql`: 24-table relational schema.
- `sql/seed.sql`: 2,919 deterministic, synthetic rows.
- `sql/views.sql`: operational settlement and data-mart reporting.
- `sql/tests*.sql`: positive/negative data checks and time predicates.
- `sql/optional/`: dialect-specific safeguards, setup and rejection checks.
- `tools/`: reproducible seed generation, native tests, mutation probes and view comparison.

## Limits

This is a relational prototype, not a payment system or commercial booking service. The portable core accepts some invalid multi-step writes that the checks then detect. Optional hardening prevents the tested ordinary conflicting mutations and cap violations; it does not prevent administrative/schema changes, disabled constraints or direct guard-table tampering. SQLite requires immediate foreign keys enabled. All staged writes of a failed business operation must be rolled back, not silently retried or skipped. Booking claims protect the claimed listing/night, not every possible application workflow. Actual tested lock-first and transaction isolation scenarios are bounded. The signed 32-bit portable price domain does not make every computed gross charge representable. Separate guest/host reversal labels share one fee-revenue account; their combined amount is verifiable but separate labels are not stored. No safety, grade or production assurance is implied.
