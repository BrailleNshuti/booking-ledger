-- =====================================================================
-- Booking Ledger - optional/sqlite_extras.sql (SQLite 3.25+ only)
-- Project: Booking Ledger (educational prototype)
-- Hardening that portable SQL cannot express. Load it AFTER schema.sql
-- and BEFORE seed.sql. Negative tests: tests_negative_extras_sqlite.sql.
-- Not possible here: SQLite has no deferred triggers, so "every event
-- sums to zero" cannot be enforced at commit; tests.sql (T53) checks it.
-- =====================================================================

-- E1 (R14) Append-only money tables.
CREATE TRIGGER trg_ledger_txn_no_update BEFORE UPDATE ON ledger_txn
BEGIN SELECT RAISE(ABORT, 'append-only: UPDATE on ledger_txn is not allowed'); END;
CREATE TRIGGER trg_ledger_txn_no_delete BEFORE DELETE ON ledger_txn
BEGIN SELECT RAISE(ABORT, 'append-only: DELETE on ledger_txn is not allowed'); END;
CREATE TRIGGER trg_ledger_entry_no_update BEFORE UPDATE ON ledger_entry
BEGIN SELECT RAISE(ABORT, 'append-only: UPDATE on ledger_entry is not allowed'); END;
CREATE TRIGGER trg_ledger_entry_no_delete BEFORE DELETE ON ledger_entry
BEGIN SELECT RAISE(ABORT, 'append-only: DELETE on ledger_entry is not allowed'); END;
CREATE TRIGGER trg_payment_no_update BEFORE UPDATE ON payment
BEGIN SELECT RAISE(ABORT, 'append-only: UPDATE on payment is not allowed'); END;
CREATE TRIGGER trg_payment_no_delete BEFORE DELETE ON payment
BEGIN SELECT RAISE(ABORT, 'append-only: DELETE on payment is not allowed'); END;
CREATE TRIGGER trg_payout_no_update BEFORE UPDATE ON payout
BEGIN SELECT RAISE(ABORT, 'append-only: UPDATE on payout is not allowed'); END;
CREATE TRIGGER trg_payout_no_delete BEFORE DELETE ON payout
BEGIN SELECT RAISE(ABORT, 'append-only: DELETE on payout is not allowed'); END;

-- E1b: prevent INSERT OR REPLACE / REPLACE from silently deleting an old
-- money row (which bypasses DELETE triggers when recursive_triggers is OFF).
-- This fail-closed insert policy also rejects conflicting INSERT OR IGNORE.
-- A legitimate idempotent retry must inspect the existing event/payload first;
-- never blindly replace or silently skip a posted row. Each independent UNIQUE
-- key is covered; redundant unique tuples containing the PK are subsumed.
CREATE TRIGGER trg_ledger_txn_no_conflicting_insert BEFORE INSERT ON ledger_txn
BEGIN
    SELECT RAISE(ABORT, 'append-only: ledger_txn txn_id already posted')
    WHERE EXISTS (SELECT 1 FROM ledger_txn x WHERE x.txn_id=NEW.txn_id);
    SELECT RAISE(ABORT, 'append-only: ledger_txn event_key already posted')
    WHERE EXISTS (SELECT 1 FROM ledger_txn x WHERE x.event_key=NEW.event_key);
END;
CREATE TRIGGER trg_ledger_entry_no_conflicting_insert BEFORE INSERT ON ledger_entry
BEGIN
    SELECT RAISE(ABORT, 'append-only: ledger_entry line already posted')
    WHERE EXISTS (SELECT 1 FROM ledger_entry x WHERE x.txn_id=NEW.txn_id AND x.line_no=NEW.line_no);
END;
CREATE TRIGGER trg_payment_no_conflicting_insert BEFORE INSERT ON payment
BEGIN
    SELECT RAISE(ABORT, 'append-only: payment txn_id already posted')
    WHERE EXISTS (SELECT 1 FROM payment x WHERE x.txn_id=NEW.txn_id);
    SELECT RAISE(ABORT, 'append-only: payment processor_ref already posted')
    WHERE EXISTS (SELECT 1 FROM payment x WHERE x.processor_ref=NEW.processor_ref);
    SELECT RAISE(ABORT, 'append-only: payment booking charge already posted')
    WHERE NEW.charge_txn_id IS NULL AND EXISTS (SELECT 1 FROM payment x
        WHERE x.booking_id=NEW.booking_id AND x.charge_txn_id IS NULL);
END;
CREATE TRIGGER trg_payout_no_conflicting_insert BEFORE INSERT ON payout
BEGIN
    SELECT RAISE(ABORT, 'append-only: payout txn_id already posted')
    WHERE EXISTS (SELECT 1 FROM payout x WHERE x.txn_id=NEW.txn_id);
    SELECT RAISE(ABORT, 'append-only: payout booking_id already posted')
    WHERE EXISTS (SELECT 1 FROM payout x WHERE x.booking_id=NEW.booking_id);
    SELECT RAISE(ABORT, 'append-only: payout bank_ref already posted')
    WHERE EXISTS (SELECT 1 FROM payout x WHERE x.bank_ref=NEW.bank_ref);
END;

-- Fee revisions are immutable in this optional profile, including REPLACE.
CREATE TRIGGER trg_fee_schedule_no_update BEFORE UPDATE ON fee_schedule
BEGIN SELECT RAISE(ABORT, 'append-only: UPDATE on fee_schedule is not allowed'); END;
CREATE TRIGGER trg_fee_schedule_no_delete BEFORE DELETE ON fee_schedule
BEGIN SELECT RAISE(ABORT, 'append-only: DELETE on fee_schedule is not allowed'); END;
CREATE TRIGGER trg_fee_schedule_no_conflicting_insert BEFORE INSERT ON fee_schedule
BEGIN
    SELECT RAISE(ABORT, 'append-only: fee_schedule schedule_id already posted')
    WHERE EXISTS (SELECT 1 FROM fee_schedule f WHERE f.schedule_id=NEW.schedule_id);
    SELECT RAISE(ABORT, 'append-only: fee_schedule valid_from already posted')
    WHERE EXISTS (SELECT 1 FROM fee_schedule f WHERE f.valid_from=NEW.valid_from);
END;

-- Internal transactional counter, maintained only by payment INSERT triggers.
-- This is an optional implementation table, not a 25th business ER entity.
-- It is initialized from the charge insert and updated atomically for each refund.
CREATE TABLE bl_charge_guard (
    charge_txn_id INTEGER NOT NULL,
    booking_id INTEGER NOT NULL,
    charge_cents INTEGER NOT NULL,
    refunded_cents INTEGER NOT NULL DEFAULT 0,
    CONSTRAINT pk_bl_charge_guard PRIMARY KEY (charge_txn_id),
    CONSTRAINT uq_bl_guard_booking UNIQUE (booking_id),
    CONSTRAINT fk_bl_guard_payment FOREIGN KEY (charge_txn_id, booking_id, charge_cents)
        REFERENCES payment (txn_id, booking_id, amount_cents),
    CONSTRAINT ck_bl_guard_total CHECK (charge_cents BETWEEN 1 AND 2147483647 AND charge_cents=ROUND(charge_cents,0)
        AND refunded_cents >= 0 AND refunded_cents=ROUND(refunded_cents,0)
        AND refunded_cents <= charge_cents)
);

-- E3: counter update after a real payment insert. SQLite serializes writers.
CREATE TRIGGER trg_payment_guard_charge AFTER INSERT ON payment
WHEN NEW.charge_txn_id IS NULL
BEGIN
    INSERT INTO bl_charge_guard(charge_txn_id,booking_id,charge_cents)
    VALUES (NEW.txn_id,NEW.booking_id,NEW.amount_cents);
END;
CREATE TRIGGER trg_payment_refund_cap AFTER INSERT ON payment
WHEN NEW.charge_txn_id IS NOT NULL AND EXISTS (
    SELECT 1 FROM payment p WHERE p.txn_id=NEW.charge_txn_id
      AND p.booking_id=NEW.booking_id AND p.amount_cents=NEW.charge_amount_cents)
-- SQLite checks the FK at statement end. Leave an invalid parent tuple to
-- the original named FK (foreign_keys=ON); valid tuples still use the guard.
BEGIN
    UPDATE bl_charge_guard SET refunded_cents=refunded_cents+NEW.amount_cents
    WHERE charge_txn_id=NEW.charge_txn_id AND booking_id=NEW.booking_id
      AND charge_cents=NEW.charge_amount_cents AND NEW.amount_cents>0
      AND refunded_cents<=charge_cents-NEW.amount_cents;
    SELECT CASE WHEN changes() <> 1 THEN RAISE(ABORT, 'refund cap: parent is not its original charge or cumulative cap exceeded') END;
END;

-- E4 (R11) At most one card charge per booking (partial unique index).
CREATE UNIQUE INDEX uq_payment_one_charge ON payment (booking_id) WHERE charge_txn_id IS NULL;

