#!/usr/bin/env python3
"""Build the database on several DBMS and compare the output of every
reporting view and mart view row by row (numbers normalised, so 15520,
15520.0 and 15520.00 count as equal). Exit code 1 on any difference.

    python3 tools/compare_engines.py postgres mysql mariadb sqlite \
        [--mysql-client "mysql -u root"] [--mariadb-client "mariadb -u root"]
"""
import argparse
import os
import sys
from decimal import Decimal, InvalidOperation

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import run_tests as rt  # noqa: E402

QUERIES = [
    ("v_booking_settlement", "SELECT * FROM v_booking_settlement ORDER BY booking_id;"),
    ("v_host_income", "SELECT * FROM v_host_income ORDER BY host_id;"),
    ("v_platform_fee_revenue", "SELECT * FROM v_platform_fee_revenue ORDER BY posted_month;"),
    ("v_refund_reconciliation", "SELECT * FROM v_refund_reconciliation ORDER BY booking_id;"),
    ("v_occupancy", "SELECT * FROM v_occupancy ORDER BY listing_id, stay_month;"),
    ("mart_dim_date", "SELECT * FROM mart_dim_date ORDER BY date_key;"),
    ("mart_dim_listing", "SELECT * FROM mart_dim_listing ORDER BY listing_id;"),
    ("mart_dim_guest", "SELECT * FROM mart_dim_guest ORDER BY guest_id;"),
    ("mart_fact_night", "SELECT * FROM mart_fact_night ORDER BY booking_id, date_key;"),
    ("mart_fact_ledger_line", "SELECT * FROM mart_fact_ledger_line ORDER BY txn_id, line_no;"),
]


def norm(v):
    try:
        d = Decimal(v)
        return str(d.normalize()) if d != 0 else "0"
    except (InvalidOperation, ValueError):
        return "" if v in ("NULL", "None") else v


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("dbms", nargs="+", choices=["postgres", "mysql", "mariadb", "sqlite"])
    ap.add_argument("--mysql-client", default="mysql -u root")
    ap.add_argument("--mariadb-client", default="mariadb -u root")
    ap.add_argument("--db", default="booking_ledger_compare")
    a = ap.parse_args()
    results = {}
    for d in a.dbms:
        if d == "sqlite":
            eng = rt.SqliteEngine(os.path.join(rt.ROOT, a.db + ".db"))
        else:
            client = a.mysql_client if d == "mysql" else a.mariadb_client
            eng = rt.CliEngine(d, client, a.db)
        eng.recreate()
        for f in ("schema.sql", "seed.sql", "views.sql"):
            ok, _, err = eng.script(rt.read(os.path.join(rt.SQL, f)))
            if not ok:
                print("%s: load %s failed: %s" % (d, f, err))
                return 1
        results[d] = {name: [[norm(c) for c in row] for row in eng.rows(q)] for name, q in QUERIES}
        print("%-8s %s" % (d, eng.version()))
        if d == "sqlite":
            os.remove(os.path.join(rt.ROOT, a.db + ".db"))
    base = a.dbms[0]
    diffs = 0
    print("\n%-24s %6s  %s" % ("view", "rows", "identical on " + ", ".join(a.dbms)))
    for name, _ in QUERIES:
        same = all(results[d][name] == results[base][name] for d in a.dbms)
        diffs += not same
        print("%-24s %6d  %s" % (name, len(results[base][name]), "yes" if same else "NO"))
        if not same:
            for d in a.dbms[1:]:
                for i, (x, y) in enumerate(zip(results[base][name], results[d][name])):
                    if x != y:
                        print("   first difference %s vs %s row %d: %s | %s" % (base, d, i, x, y))
                        break
    print("\nRESULT: " + ("all views return identical results" if not diffs else "%d views differ" % diffs))
    return 1 if diffs else 0


if __name__ == "__main__":
    sys.exit(main())
