#!/usr/bin/env python3
"""Mutation check: corrupt the seeded data in 19 targeted ways and confirm that
tests.sql reports a FAIL for each (proves the assertions can actually fail).
Runs on SQLite through Python's sqlite3 module; stdlib only.

    python3 tools/mutation_check.py
"""
import os
import sqlite3
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
DEV = os.path.dirname(HERE)
sys.path.insert(0, HERE)
import run_tests as r  # noqa: E402

base = "".join(open(os.path.join(DEV, 'sql', f)).read() for f in ['schema.sql', 'seed.sql', 'views.sql'])
tests = open(os.path.join(DEV, 'sql', 'tests.sql')).read() + open(os.path.join(DEV, 'sql', 'tests_time_sqlite.sql')).read()
M = {
 'payout amount off by 1 euro': "UPDATE payout SET amount_cents = 19300 WHERE booking_id = 1",
 'unbalanced ledger line': "UPDATE ledger_entry SET signed_cents = signed_cents + 1 WHERE txn_id = 3 AND line_no = 1",
 'active night without claim': "DELETE FROM night_claim WHERE listing_id = 1 AND stay_date = '2026-03-17'",
 'cancelled booking keeps claim': "INSERT INTO night_claim VALUES (6, '2026-04-20', 29)",
 'stale fee schedule pinned': "UPDATE booking SET schedule_id = 20 WHERE booking_id = 7",
 'payout too early': "UPDATE ledger_txn SET posted_at = '2026-03-16 20:00:00' WHERE txn_id = 3",
 'review before departure': "UPDATE review SET written_at = '2026-03-17 08:00:00' WHERE review_id = 1",
 'review by stranger': "UPDATE review SET author_id = 36 WHERE review_id = 3",
 'listing published without photo': "UPDATE listing SET state = 'published' WHERE listing_id = 24",
 'party above capacity': "UPDATE booking SET party_size = 9 WHERE booking_id = 7",
 'charge wrong rounding': "UPDATE payment SET amount_cents = amount_cents + 1 WHERE txn_id = 6",
 'missing booked night': "DELETE FROM night_claim WHERE booking_id = 32 AND stay_date = '2026-03-25'; DELETE FROM booked_night WHERE booking_id = 32 AND stay_date = '2026-03-25'",
 'delegate owns listing': "UPDATE rate_delegation SET delegate_id = 5 WHERE listing_id = 5",
 'refund card swapped': "UPDATE payment SET card_token = 'tok_other' WHERE txn_id = 9",
 'host account of other host': "UPDATE ledger_entry SET account_id = 5 WHERE txn_id = 3 AND line_no = 1",
 'charge cash line moved to revenue': "UPDATE ledger_entry SET account_id = 2 WHERE account_id = 1 AND txn_id = (SELECT txn_id FROM ledger_txn WHERE event_key = 'B0007-charge')",
 'booking outside calendar, no nights': "INSERT INTO booking VALUES (99, 3, 30, 21, '2026-05-01 10:00:00', '2026-06-01', '2026-06-03', 1, 'confirmed', NULL, NULL)",
 'second card charge for a booking': "INSERT INTO ledger_txn VALUES (9100, 7, 'B0007-charge-2', 'charge', '2026-02-02 09:00:09', 'EUR'); INSERT INTO ledger_entry VALUES (9100, 1, 1, 100), (9100, 2, 2, -100); INSERT INTO payment VALUES (9100, 7, NULL, 'tok_x', 'pi_x', 100, NULL)",
 'check_out one day after last night': "UPDATE booking SET check_out = '2026-04-15' WHERE booking_id = 25 AND check_out = '2026-04-14'",
}
missed = 0
for name, mut in M.items():
    path = os.path.join(DEV, 'mutation_check.db')
    if os.path.exists(path): os.remove(path)
    e = r.SqliteEngine(path)
    ok, _, err = e.script(base); assert ok, err
    con = sqlite3.connect(path); con.executescript(mut); con.commit(); con.close()
    ok, out, err = e.script(tests)
    fails = [x[0] for x in r.parse_results(out) if x[6] != 'PASS']
    missed += 0 if (ok and fails) else 1
    print('%-34s caught by: %s' % (name, ", ".join(fails) if fails else 'NOTHING  <-- weak') if ok else name + ' ERR ' + err)
os.remove(path)
print('mutations: %d   caught: %d' % (len(M), len(M) - missed))
sys.exit(1 if missed else 0)
