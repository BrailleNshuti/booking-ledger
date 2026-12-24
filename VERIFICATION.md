# Verification

Candidate: R4.2 (public packaging changes metadata comments only; executable statements and fixture data unchanged).

Native rebuild/test results on 24 December 2026 using local disposable databases:

| Database | Version | Positive checks | Negative rejections with extras | Targeted refund fixture outcomes |
|---|---|---:|---:|---:|
| SQLite | 3.49.1 | 107/107 | 44/44 | 23/23 |
| PostgreSQL | 16.16 | 107/107 | 36/36 | 23/23 |
| MySQL | 8.0.46 | 107/107 | 34/34 | 23/23 |
| MariaDB | 10.11.20 | 107/107 | 34/34 | 23/23 |

Native suites used each engine, with extra safeguards enabled on clean installation. The targeted refund tests exercised actual positive SQL and settlement balances on disposable core fixtures via a separate private engineering reviewer harness. They are distinct from the 107 native checks. Row fingerprints after negative attempts matched. Earlier R4 independent testing found 10 explicitly ordered views / 527 rows identical across the four engines, and exercised concrete guarded races and REPLACE/IGNORE behavior; the tested schema/views/guard code and seed data are unchanged here. These are bounded results, not universal equivalence or production certification.

Independent packaging smoke after metadata cleanup: SQLite core 107/107 + 29/29 negatives, SQLite extras 107/107 + 44/44 negatives, 19/19 mutation probes, all exit zero. The public generator still reproduces the packaged seed exactly after newline normalization.
