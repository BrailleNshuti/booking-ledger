# Verification

R5 source revision from public R4.2 commit 39fd39cc48055eab725ca0566ac4824e936b460f. Actual local disposable native-engine runs on 24 December 2026.

| Database | Version | Core positive | Core negative | Extras positive | Extras negative |
|---|---|---:|---:|---:|---:|
| SQLite | 3.49.1 | 111/111 | 54/54 | 111/111 | 73/73 |
| PostgreSQL | 16.16 | 111/111 | 29/29 | 111/111 | 39/39 |
| MySQL | 8.0.46 | 111/111 | 29/29 | 111/111 | 37/37 |
| MariaDB | 10.11.20 | 111/111 | 29/29 | 111/111 | 37/37 |

All eight native suites exited successfully; rejected operations left identical full row fingerprints. SQLite core includes 25 engine-specific integer-domain negative fixtures. Optional profile additionally checks immutable fee revisions and existing ledger protections. The generator and stored synthetic seed are unchanged; 24 core tables, 2,919 rows, minimum 20 per table. All ten explicitly ordered views (527 rows total) returned identical typed results on all four tested engines; numeric normalization applies only to declared numeric view columns, not text or SQL NULL.

## Adversarial regressions

The public test runner in tools/regression_check.py checks the actual SQL on scratch fixtures, including payout account/shape, recovery chronology, timestamp ties, minimum stay with mixed plans, chronological integrity, cyclic hierarchy, fee revision protection, lossless field transport, and 23 prior refund-rounding cases. All expected substantive outcomes passed on the four tested engines (SQLite additionally tests malformed dates, whole-cent money and SQLite-only replacement paths). One PostgreSQL transport-check expectation was initially incorrect: Windows text-mode CLI had expanded the test input LF to CRLF and the database preserved it accurately. The test-only fixture now constructs exact LF/CRLF using database-side character functions; this corrected isolated test was rerun on all four engines and passed. The entire PostgreSQL public regression suite was then rerun on the corrected tool and passed. No implementation SQL, transport, or other test changed, so the unchanged earlier cases on the other engines remain valid evidence. Both earlier bad cases and valid controls are tested. The prior 23/23 refund-rounding fixtures passed on each engine, with exact settlement balances.

Extended SQLite: 84 balanced appended-account pair probes were all detected, and 144 deterministic valid post-payout refund/recovery histories passed with independent expected balances. A separate bounded private reviewer probe tested 24 additional legal mixed pre-/post-payout histories, including same-second event order; all passed. These are bounded 168 histories, not a proof over all possible transactions. The original mutation check caught 19/19 mutations. Seeded and adversarial tests do not guarantee arbitrary production operations, administrative changes or distributed concurrency.

## Manual SQL installation

The current native PostgreSQL, MySQL and MariaDB root-of-repository installation/test scripts reproduced 24 core tables, 2,919 rows and ten views, plus all 111 positive assertions. MariaDB with its documented --abort-source-on-error flag returned nonzero on an injected seed error (zero committed seed ledger events) and on a restricted account missing CREATE VIEW permission (complete seed remained, no views, nonzero exit). This corrects the former silent partial-seed outcome. SQLite's Python native runner is independently verified; the standalone sqlite3 shell wrapper was not rerun here because that CLI was not available on the test host.

Historical R4.2 independently tested bounded guarded refund/charge races and ordinary SQLite REPLACE/IGNORE protection; the payment-guard logic, seed and view definitions relevant to these results are unchanged, except strengthened integer-domain checks. No fresh exhaustive concurrency campaign is claimed for R5. The checks detect specific invalid multi-step writes; they do not seal all events against new lines or protect from privileged administrative changes. See README for the required cooperating writer protocol and tested scope.

## Portfolio review after R5

The later review keeps schema, seed, view queries and SQL assertions unchanged. The public bounded regression adds a late-night arrival within the reserved range and a departure-before-arrival rejection. The review explicitly does not invent checkout cutoffs or property time-zone conversion.

- Fresh SQLite 3.49.1 local run: core 111/111 assertions and 54/54 rejections; extras 111/111 and 73/73. Mutation check 19/19; bounded regression 42/42 groups (including the 23 refund-rounding cases). All four commands exited zero.
- Fresh scoped synthetic probes on SQLite 3.49.1, PostgreSQL 16.16, MySQL 8.0.46 and MariaDB 10.11.20: 7 outcomes per profile (core and optional), 56/56 expected outcomes in total. Nullable arrival and late-night arrival within the stay pass; a pre-check-in arrival is detected by T87; departure before arrival is rejected by the named constraint. Checkout-day and post-range arrivals also pass, confirming the documented upper-date limitation, not universal business validity.
- Deliberately invalid duplicate completed stays without claims produced 31 offered nights, 33 occupied, 106.5% occupancy. T23, T75 and T76 detected this invalid input on all four engines/profiles. Reporting assumes valid committed data; no artificial 100% cap or unsupported live-data auditor is claimed.
- Fresh MariaDB 10.11.20 full native runner: core 111/111 positive, 29/29 negatives; extras 111/111 positive, 37/37 negatives. Both exited zero, with identical row fingerprints before/after failed transactions.
- The lightweight Linux/Windows SQLite workflow runs the four locally verified commands, with read-only permissions and pinned action revisions. Hosted CI has not yet been executed for this review. PostgreSQL/MySQL full native results above are the preserved R5 results; the later review reran only the targeted scope probes on those two engines.
