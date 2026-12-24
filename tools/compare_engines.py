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
from decimal import Decimal

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import run_tests as rt  # noqa: E402

# (view, explicit ORDER BY, numeric-column indexes). Text/date values stay text.
VIEWS = [
    ("v_booking_settlement","booking_id", (0,1,2,4,5,6,7,8,9,10,11,12,13)),
    ("v_host_income","host_id",(0,2,3,4,5,6,7)),
    ("v_platform_fee_revenue","posted_month",(1,2,3,4)),
    ("v_refund_reconciliation","booking_id",(0,1,2,3,4,5,6,7,8,9)),
    ("v_occupancy","listing_id, stay_month",(0,2,3,4)),
    ("mart_dim_date","date_key",(4,)),
    ("mart_dim_listing","listing_id",(0,3,5)),
    ("mart_dim_guest","guest_id",(0,)),
    ("mart_fact_night","booking_id, date_key",(0,2,3,4,6,7,8,9,10)),
    ("mart_fact_ledger_line","txn_id, line_no",(0,1,2,3,4,8)),
]

def norm(v,numeric):
    if v is None:
        return None
    if not numeric:
        return str(v)
    # Exact numeric equivalence only for numeric columns; no special NULL text.
    d=Decimal(str(v))
    if not d.is_finite():
        raise ValueError("nonfinite numeric view cell")
    return str(d.normalize()) if d != 0 else "0"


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
        results[d] = {name: [[norm(cell,i in numeric) for i,cell in enumerate(row)]
                             for row in eng.structured_rows(name,order)]
                     for name,order,numeric in VIEWS}
        print("%-8s %s" % (d, eng.version()))
        if d == "sqlite":
            os.remove(os.path.join(rt.ROOT, a.db + ".db"))
    base = a.dbms[0]
    diffs = 0
    print("\n%-24s %6s  %s" % ("view", "rows", "identical on " + ", ".join(a.dbms)))
    for name, _, _ in VIEWS:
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
