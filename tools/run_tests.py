#!/usr/bin/env python3
"""Booking Ledger - full rebuild and test run on one DBMS (stdlib only).

    python3 tools/run_tests.py postgres [--extras]
    python3 tools/run_tests.py mysql    [--extras] [--client "mysql -u root -p"]
    python3 tools/run_tests.py mariadb  [--extras] [--client "mariadb -u root"]
    python3 tools/run_tests.py sqlite   [--extras] [--db booking_ledger_test.db]

Steps (the run stops with exit code 1 at the first failed step):
  1. drop and recreate the database
  2. load schema.sql, [optional extras], seed.sql, views.sql
  3. run tests.sql and tests_time_*.sql; every assertion must PASS
  4. fingerprint all core tables (and optional guard if loaded; row count + SHA-256 of the ordered rows)
  5. run every negative test twice: setup alone must succeed, setup plus
     the "@fails" statement must fail with the named constraint
  6. fingerprint again; the data must be unchanged
PostgreSQL uses psql (connection from PGHOST/PGPORT/PGUSER/PGPASSWORD),
MySQL/MariaDB use the command-line client given by --client, SQLite uses
Python's built-in sqlite3 module. --evidence FILE writes the transcript.
"""
import argparse
import datetime
import hashlib
import json
import os
import re
import shlex
import sqlite3
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SQL = os.path.join(ROOT, "sql")
OPT = os.path.join(SQL, "optional")

TABLES = ["app_user", "guest_profile", "host_profile", "social_identity", "social_contact",
          "location", "listing", "listing_photo", "amenity", "listing_amenity", "calendar_day",
          "rate_plan", "rate_delegation", "nightly_offer", "fee_schedule", "booking",
          "booked_night", "night_claim", "ledger_account", "ledger_txn", "ledger_entry",
          "payment", "payout", "review"]
TWO_COLUMN = {"calendar_day", "amenity", "listing_amenity"}
FK_COLUMNS = {}

LOG = []


def schema_foreign_keys():
    """Map each fk_ constraint name in schema.sql to (child table, child columns)."""
    text = read(os.path.join(SQL, "schema.sql"))
    fks = {}
    for m in re.finditer(r"CREATE TABLE (\w+) \((.*?)\n\);", text, re.S):
        for f in re.finditer(r"CONSTRAINT (fk_\w+) FOREIGN KEY \(([^)]*)\)", m.group(2)):
            fks[f.group(1)] = (m.group(1), tuple(c.strip() for c in f.group(2).split(",")))
    return fks


def say(text=""):
    print(text)
    LOG.append(text)


def read(path):
    with open(path, encoding="utf-8") as f:
        return f.read()


# --------------------------------------------------------------------- engines
class CliEngine:
    """psql or mysql/mariadb command-line client."""

    def __init__(self, kind, client, db):
        self.kind, self.client, self.db = kind, client, db

    def _cmd(self, db, tabular=False):
        if self.kind == "postgres":
            cmd = ["psql", "-X", "-q", "-v", "ON_ERROR_STOP=1", "-d", db]
            if tabular:
                cmd += ["-A", "-t", "-F", "\t"]
            return cmd
        cmd = shlex.split(self.client) + ["--batch", "--raw", "--skip-column-names",
                                          "--init-command=SET time_zone='+00:00'"]
        return cmd + ([db] if db else [])

    def script(self, sql, db=None, tabular=False):
        p = subprocess.run(self._cmd(self.db if db is None else db, tabular), input=sql, text=True,
                           capture_output=True)
        err = "\n".join(l for l in p.stderr.splitlines() if "NOTICE" not in l and l.strip())
        return p.returncode == 0, p.stdout, err

    def rows(self, sql):
        ok, out, err = self.script(sql, tabular=True)
        if not ok:
            raise RuntimeError(err)
        return [l.split("\t") for l in out.splitlines() if l.strip()]

    def structured_rows(self, table, order):
        # Only internal table/view names and SQL identifiers from schema metadata.
        if not re.fullmatch(r"[a-z_][a-z0-9_]*", table):
            raise ValueError("invalid table name")
        if not re.fullmatch(r"[a-z0-9_, ]+", order):
            raise ValueError("invalid row ordering")
        scope = "table_schema='public'" if self.kind == "postgres" else "table_schema=DATABASE()"
        columns = [r[0] for r in self.rows(
            "SELECT column_name FROM information_schema.columns WHERE "+scope+
            " AND table_name='"+table+"' ORDER BY ordinal_position;")]
        if not columns or not all(re.fullmatch(r"[a-z_][a-z0-9_]*", c) for c in columns):
            raise ValueError("missing or unsupported columns for "+table)
        expr=[]
        for c in columns:
            if self.kind == "postgres":
                expr.append("CASE WHEN "+c+" IS NULL THEN 'N' ELSE 'V'||encode(convert_to(CAST("+c+" AS text),'UTF8'),'hex') END")
            else:
                expr.append("CASE WHEN "+c+" IS NULL THEN 'N' ELSE CONCAT('V',HEX(CONVERT("+c+" USING utf8mb4))) END")
        raw=self.rows("SELECT "+", ".join(expr)+" FROM "+table+" ORDER BY "+order+";")
        result=[]
        for row in raw:
            if len(row)!=len(columns):
                raise ValueError("structured row width mismatch for "+table)
            decoded=[]
            for field in row:
                if field=="N":decoded.append(None)
                elif field.startswith("V"):decoded.append(bytes.fromhex(field[1:]).decode("utf-8"))
                else:raise ValueError("invalid encoded field")
            result.append(decoded)
        return result

    def recreate(self):
        if self.kind == "postgres":
            ok, _, err = self.script("DROP DATABASE IF EXISTS %s;\nCREATE DATABASE %s;\n" % (self.db, self.db),
                                     db="postgres")
        else:
            ok, _, err = self.script("DROP DATABASE IF EXISTS %s; CREATE DATABASE %s;" % (self.db, self.db),
                                     db="")
        if not ok:
            raise RuntimeError(err)

    def version(self):
        return self.rows("SELECT version();")[0][0]


class SqliteEngine:
    def __init__(self, path):
        self.path = path

    def _connect(self):
        con = sqlite3.connect(self.path, isolation_level=None)
        con.execute("PRAGMA foreign_keys = ON")
        return con

    @staticmethod
    def statements(sql):
        buf = ""
        for line in sql.splitlines(keepends=True):
            buf += line
            if sqlite3.complete_statement(buf):
                stmt = buf.strip()
                buf = ""
                if stmt and not all(l.strip().startswith("--") or not l.strip() for l in stmt.splitlines()):
                    yield stmt
        if buf.strip() and not all(l.strip().startswith("--") or not l.strip() for l in buf.splitlines()):
            yield buf.strip()

    def script(self, sql, tabular=False):
        con = self._connect()
        out = []
        try:
            for stmt in self.statements(sql):
                cur = con.execute(stmt)
                if cur.description:
                    for r in cur.fetchall():
                        out.append("\t".join("" if v is None else str(v) for v in r))
            return True, "\n".join(out), ""
        except sqlite3.Error as e:
            return False, "\n".join(out), str(e)
        finally:
            con.close()

    def rows(self, sql):
        ok, out, err = self.script(sql)
        if not ok:
            raise RuntimeError(err)
        return [l.split("\t") for l in out.splitlines() if l.strip()]

    def structured_rows(self, table, order):
        # Native SQLite values: no CLI delimiters, loss of NULL, or JSON dependency.
        if not re.fullmatch(r"[a-z_][a-z0-9_]*", table) or not re.fullmatch(r"[a-z0-9_, ]+", order):
            raise ValueError("invalid table or ordering")
        con=self._connect()
        try:
            return [list(row) for row in con.execute("SELECT * FROM "+table+" ORDER BY "+order)]
        finally:
            con.close()

    def fk_violations(self, setup, failing):
        """SQLite errors do not name the foreign key. Defer FK checks, run the
        statement, and ask foreign_key_check which key (child columns) broke."""
        con = self._connect()
        try:
            stmts = list(self.statements(setup)) + ["PRAGMA defer_foreign_keys = ON"]
            stmts += [x for x in self.statements(failing) if x.upper().rstrip(";") not in ("ROLLBACK", "COMMIT")]
            for stmt in stmts:
                con.execute(stmt)
            found = set()
            for table, _rowid, _parent, fkid in con.execute("PRAGMA foreign_key_check").fetchall():
                cols = [r[3] for r in con.execute("PRAGMA foreign_key_list(%s)" % table).fetchall() if r[0] == fkid]
                found.add((table, tuple(cols)))
            return found
        finally:
            con.close()

    def recreate(self):
        for suffix in ("", "-journal", "-wal", "-shm"):
            if os.path.exists(self.path + suffix):
                os.remove(self.path + suffix)

    def version(self):
        return "SQLite " + sqlite3.sqlite_version


# --------------------------------------------------------------------- helpers
def expected_patterns(dbms, table, expect):
    """Return the substrings an error message must contain."""
    if expect.startswith("raise:"):
        return [expect[len("raise:"):]]
    name = expect
    kind = "unique" if name.startswith(("pk_", "uq_")) else ("fk" if name.startswith("fk_") else "check")
    if dbms == "postgres":
        return {"unique": ['violates unique constraint "%s"' % name],
                "fk": ['violates foreign key constraint "%s"' % name],
                "check": ['violates check constraint "%s"' % name]}[kind]
    if dbms in ("mysql", "mariadb"):
        if kind == "unique":
            key = "PRIMARY" if name.startswith("pk_") else name
            return ["Duplicate entry", key]
        if kind == "fk":
            return ["foreign key constraint fails", "CONSTRAINT `%s`" % name]
        return ["Check constraint '%s' is violated" % name] if dbms == "mysql" else ["CONSTRAINT `%s` failed" % name]
    # sqlite reports the table/columns for UNIQUE and no name for FOREIGN KEY
    return {"unique": ["UNIQUE constraint failed: %s." % table],
            "fk": ["FOREIGN KEY constraint failed"],
            "check": ["CHECK constraint failed: %s" % name]}[kind]


def parse_blocks(sql):
    blocks = []
    for part in re.split(r"(?m)^-- @test ", sql)[1:]:
        header, body = part.split("\n", 1)
        tid, req, table, expect, purpose = [x.strip() for x in header.split("|", 4)]
        setup, failing = body.split("-- @fails\n", 1)
        blocks.append(dict(id=tid, req=req, table=table, expect=expect, purpose=purpose,
                           setup=setup, failing=failing))
    return blocks


def fingerprint(eng, tables=TABLES):
    fp = {}
    for t in tables:
        order = "1, 2" if t in TWO_COLUMN else "1, 2, 3"
        rows = eng.structured_rows(t, order)
        # Native row boundaries, strings, NULL and numeric values are preserved.
        # Hash full SHA256; within-engine before/after, not a cross-engine digest.
        def encode_other(value):
            if isinstance(value, bytes):
                return {"blob_hex":value.hex()}
            raise TypeError("unsupported fingerprint value "+repr(type(value)))
        h = hashlib.sha256(json.dumps(rows,ensure_ascii=False,separators=(",",":"),default=encode_other).encode("utf-8")).hexdigest()
        fp[t] = (len(rows), h)
    return fp


def parse_results(text):
    res = []
    for line in text.splitlines():
        cols = line.split("\t")
        if len(cols) == 7 and re.match(r"^[CT]\d\d$", cols[0]):
            res.append(cols)
    return res


# --------------------------------------------------------------------- main
def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("dbms", choices=["postgres", "mysql", "mariadb", "sqlite"])
    ap.add_argument("--extras", action="store_true", help="also load and test sql/optional/<dbms>_extras.sql")
    ap.add_argument("--db", default=None, help="database name (SQLite: file path)")
    ap.add_argument("--client", default=None, help="MySQL/MariaDB client command, e.g. \"mysql -u root -p\"")
    ap.add_argument("--evidence", default=None, help="write the transcript to this file")
    a = ap.parse_args()

    if a.dbms == "sqlite":
        eng = SqliteEngine(a.db or os.path.join(ROOT, "booking_ledger_test.db"))
    else:
        client = a.client or ("mariadb -u root" if a.dbms == "mariadb" else "mysql -u root")
        eng = CliEngine(a.dbms, client, a.db or "booking_ledger_test")
    global FK_COLUMNS
    FK_COLUMNS = schema_foreign_keys()
    family = "mysql" if a.dbms in ("mysql", "mariadb") else a.dbms
    failures = []

    say("Booking Ledger test run")
    say("date (UTC): " + datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%d %H:%M:%S"))
    say("dbms: %s   extras: %s" % (a.dbms, "yes" if a.extras else "no"))

    # 1-2 build
    eng.recreate()
    say("server: " + eng.version())
    files = ["schema.sql"] + (["optional/%s_extras.sql" % family] if a.extras else []) + ["seed.sql", "views.sql"]
    for f in files:
        ok, _, err = eng.script(read(os.path.join(SQL, f)))
        say("load %-30s %s" % (f, "ok" if ok else "FAILED: " + err))
        if not ok:
            failures.append("load " + f)
            return finish(a, failures)

    # 3 positive assertions
    say("")
    say("== Positive assertions (tests.sql + tests_time_%s.sql) ==" % ("sqlite" if a.dbms == "sqlite" else "standard"))
    results = []
    for f in ["tests.sql", "tests_time_sqlite.sql" if a.dbms == "sqlite" else "tests_time_standard.sql"]:
        ok, out, err = eng.script(read(os.path.join(SQL, f)), tabular=True)
        if not ok:
            say("run %s FAILED: %s" % (f, err))
            failures.append("run " + f)
            return finish(a, failures)
        results += parse_results(out)
    say("%-4s %-6s %-62s %2s %10s %10s  %s" % ("id", "req", "check", "op", "expected", "actual", "outcome"))
    for r in results:
        say("%-4s %-6s %-62s %2s %10s %10s  %s" % (r[0], r[1], r[2][:62], r[3], r[4], r[5], r[6]))
    passed = sum(1 for r in results if r[6] == "PASS")
    failed = [r[0] for r in results if r[6] != "PASS"]
    say("assertions: %d   passed: %d   failed: %d" % (len(results), passed, len(failed)))
    if failed or len(results) != 111:
        failures.append("assertions " + ",".join(failed) + (" (expected 111)" if len(results) != 111 else ""))

    # Optional operational guard must match charge records AND all direct refunds.
    checked_tables = TABLES + (["bl_charge_guard"] if a.extras else [])
    if a.extras:
        mismatch = eng.rows("""SELECT COUNT(*) FROM payment p LEFT JOIN bl_charge_guard g ON g.charge_txn_id=p.txn_id
          WHERE p.charge_txn_id IS NULL AND (g.charge_txn_id IS NULL OR g.booking_id<>p.booking_id
            OR g.charge_cents<>p.amount_cents OR g.refunded_cents<>COALESCE((SELECT SUM(r.amount_cents)
                 FROM payment r WHERE r.charge_txn_id=p.txn_id),0));""")[0][0]
        wrong_parent = eng.rows("""SELECT COUNT(*) FROM bl_charge_guard g JOIN payment p ON p.txn_id=g.charge_txn_id
                                  WHERE p.charge_txn_id IS NOT NULL;""")[0][0]
        say("optional charge guard mismatches: %s; noncharge parents: %s" % (mismatch, wrong_parent))
        if int(mismatch) or int(wrong_parent):
            failures.append("optional guard reconciliation")
    # 4 fingerprint
    before = fingerprint(eng, checked_tables)
    say("")
    say("== Table fingerprints before negative tests (rows, sha256) ==")
    for t in checked_tables:
        say("%-16s %6d  %s" % (t, before[t][0], before[t][1]))

    # 5 negative tests
    neg_files = ["tests_negative.sql"]
    if a.dbms == "sqlite":
        neg_files.append("tests_negative_sqlite.sql")
    if a.extras:
        neg_files.append("optional/tests_negative_extras_%s.sql" % family)
    blocks = []
    for f in neg_files:
        blocks += parse_blocks(read(os.path.join(SQL, f)))
    say("")
    say("== Negative tests: setup must succeed, the @fails statement must be rejected ==")
    neg_ok = 0
    for b in blocks:
        ok_setup, _, err_setup = eng.script(b["setup"] + "ROLLBACK;\n")
        ok_fail, _, err_fail = eng.script(b["setup"] + b["failing"])
        msg = " ".join(err_fail.split())
        if "ERROR" in msg:                      # MariaDB echoes the statement first
            msg = msg[msg.find("ERROR"):]
        pats = expected_patterns(a.dbms, b["table"], b["expect"])
        # SQLite's optional pre-insert guards deliberately reject before the
        # native UNIQUE constraint (also catching REPLACE). Preserve exact
        # native named/column expectations in unprotected core tests; require
        # the precise guard message for these two existing optional paths.
        if a.dbms == "sqlite" and a.extras:
            stricter = {"N20": "append-only: payout booking_id already posted",
                        "N24": "append-only: ledger_txn event_key already posted"}
            if b["id"] in stricter:
                pats = [stricter[b["id"]]]
        good = ok_setup and (not ok_fail) and all(p in msg for p in pats)
        if good and a.dbms == "sqlite" and b["expect"].startswith("fk_"):
            want = FK_COLUMNS[b["expect"]]
            got = eng.fk_violations(b["setup"], b["failing"])
            good = got == {want}
            msg += " [foreign_key_check: %s]" % ", ".join("%s(%s)" % (t, ",".join(c)) for t, c in sorted(got))
        neg_ok += good
        say("%s %-4s %-4s %-28s %s" % ("PASS" if good else "FAIL", b["id"], b["req"], b["expect"], b["purpose"]))
        say("      setup: %s | rejected with: %s" % ("ok" if ok_setup else "FAILED " + err_setup, msg[:230]))
        if not good:
            failures.append("negative " + b["id"])
    say("negative tests: %d   rejected as expected: %d" % (len(blocks), neg_ok))

    # 6 unchanged state
    after = fingerprint(eng, checked_tables)
    same = before == after
    say("")
    say("== State after negative tests: %s ==" % ("identical to before (all attempts rolled back)" if same
                                                  else "CHANGED"))
    if not same:
        for t in checked_tables:
            if before[t] != after[t]:
                say("changed: %s %s -> %s" % (t, before[t], after[t]))
        failures.append("state changed")
    return finish(a, failures)


def finish(a, failures):
    say("")
    say("RESULT: " + ("ALL CHECKS PASSED" if not failures else "FAILED: " + "; ".join(failures)))
    if a.evidence:
        with open(a.evidence, "w", encoding="utf-8") as f:
            f.write("\n".join(LOG) + "\n")
    return 0 if not failures else 1


if __name__ == "__main__":
    sys.exit(main())
