-- =====================================================================
-- Booking Ledger - optional/postgres_extras.sql (PostgreSQL 13+ only)
-- Project: Booking Ledger (educational prototype)
-- Hardening that portable SQL cannot express. Load it AFTER schema.sql
-- and BEFORE seed.sql, so the seed itself is checked by these rules.
-- Uses PL/pgSQL triggers, a deferred constraint trigger and a partial
-- unique index. Negative tests: tests_negative_extras_postgres.sql.
-- =====================================================================

-- E1 (R14) Append-only money tables: posted events are corrected by new
--    offsetting events, never by UPDATE or DELETE.
CREATE OR REPLACE FUNCTION bl_reject_change() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    RAISE EXCEPTION 'append-only: % on % is not allowed', TG_OP, TG_TABLE_NAME;
END;
$$;
CREATE TRIGGER trg_ledger_txn_append_only BEFORE UPDATE OR DELETE ON ledger_txn
    FOR EACH ROW EXECUTE FUNCTION bl_reject_change();
CREATE TRIGGER trg_ledger_entry_append_only BEFORE UPDATE OR DELETE ON ledger_entry
    FOR EACH ROW EXECUTE FUNCTION bl_reject_change();
CREATE TRIGGER trg_payment_append_only BEFORE UPDATE OR DELETE ON payment
    FOR EACH ROW EXECUTE FUNCTION bl_reject_change();
CREATE TRIGGER trg_payout_append_only BEFORE UPDATE OR DELETE ON payout
    FOR EACH ROW EXECUTE FUNCTION bl_reject_change();

CREATE TRIGGER trg_fee_schedule_append_only BEFORE UPDATE OR DELETE ON fee_schedule
    FOR EACH ROW EXECUTE FUNCTION bl_reject_change();

-- E2 (R14) Balanced events, checked at COMMIT: every event has at least
--    two lines and its lines sum to zero. DEFERRABLE INITIALLY DEFERRED
--    lets a transaction insert the header and lines in any order.
CREATE OR REPLACE FUNCTION bl_check_balanced() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE
    n_lines integer;
    total   bigint;
BEGIN
    SELECT COUNT(*), COALESCE(SUM(signed_cents), 0) INTO n_lines, total
    FROM ledger_entry WHERE txn_id = NEW.txn_id;
    IF n_lines < 2 OR total <> 0 THEN
        RAISE EXCEPTION 'unbalanced event: txn % has % lines summing to %',
            NEW.txn_id, n_lines, total;
    END IF;
    RETURN NULL;
END;
$$;
CREATE CONSTRAINT TRIGGER trg_ledger_txn_balanced AFTER INSERT ON ledger_txn
    DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION bl_check_balanced();
CREATE CONSTRAINT TRIGGER trg_ledger_entry_balanced AFTER INSERT ON ledger_entry
    DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION bl_check_balanced();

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

-- E3: UPDATE locks and changes the counter row; a stale RR writer must retry
-- the entire failed transaction (40001). No old aggregate snapshot can pass.
CREATE OR REPLACE FUNCTION bl_apply_payment_guard() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    IF NEW.charge_txn_id IS NULL THEN
        INSERT INTO bl_charge_guard(charge_txn_id,booking_id,charge_cents)
        VALUES (NEW.txn_id,NEW.booking_id,NEW.amount_cents);
    ELSE
        UPDATE bl_charge_guard SET refunded_cents=refunded_cents+NEW.amount_cents
        WHERE charge_txn_id=NEW.charge_txn_id AND booking_id=NEW.booking_id
          AND charge_cents=NEW.charge_amount_cents AND NEW.amount_cents>0
          AND refunded_cents<=charge_cents-NEW.amount_cents;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'refund cap: parent is not its original charge or cumulative cap exceeded';
        END IF;
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER trg_payment_refund_cap AFTER INSERT ON payment
    FOR EACH ROW EXECUTE FUNCTION bl_apply_payment_guard();

-- E4 (R11) At most one card charge per booking (partial unique index).
CREATE UNIQUE INDEX uq_payment_one_charge ON payment (booking_id)
    WHERE charge_txn_id IS NULL;
