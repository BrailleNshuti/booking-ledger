-- =====================================================================
-- Booking Ledger - optional/mysql_extras.sql (MySQL 8.0 and MariaDB 10.4+)
-- Project: Booking Ledger (educational prototype)
-- Hardening that portable SQL cannot express. Load it AFTER schema.sql
-- and BEFORE seed.sql with the mysql command-line client (it uses the
-- client's DELIMITER command). Negative tests:
-- tests_negative_extras_mysql.sql.
-- Not possible here: MySQL has no deferred constraints, so "every event
-- sums to zero" cannot be enforced at commit; tests.sql (T53) checks it.
-- With binary logging on, creating triggers needs the SUPER privilege
-- or log_bin_trust_function_creators = 1.
-- =====================================================================

DELIMITER //

-- E1 (R14) Append-only money tables.
CREATE TRIGGER trg_ledger_txn_no_update BEFORE UPDATE ON ledger_txn FOR EACH ROW
BEGIN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'append-only: UPDATE on ledger_txn is not allowed'; END//
CREATE TRIGGER trg_ledger_txn_no_delete BEFORE DELETE ON ledger_txn FOR EACH ROW
BEGIN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'append-only: DELETE on ledger_txn is not allowed'; END//
CREATE TRIGGER trg_ledger_entry_no_update BEFORE UPDATE ON ledger_entry FOR EACH ROW
BEGIN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'append-only: UPDATE on ledger_entry is not allowed'; END//
CREATE TRIGGER trg_ledger_entry_no_delete BEFORE DELETE ON ledger_entry FOR EACH ROW
BEGIN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'append-only: DELETE on ledger_entry is not allowed'; END//
CREATE TRIGGER trg_payment_no_update BEFORE UPDATE ON payment FOR EACH ROW
BEGIN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'append-only: UPDATE on payment is not allowed'; END//
CREATE TRIGGER trg_payment_no_delete BEFORE DELETE ON payment FOR EACH ROW
BEGIN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'append-only: DELETE on payment is not allowed'; END//
CREATE TRIGGER trg_payout_no_update BEFORE UPDATE ON payout FOR EACH ROW
BEGIN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'append-only: UPDATE on payout is not allowed'; END//
CREATE TRIGGER trg_payout_no_delete BEFORE DELETE ON payout FOR EACH ROW
BEGIN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'append-only: DELETE on payout is not allowed'; END//

-- Fee schedules are immutable revisions in the optional profile.
CREATE TRIGGER trg_fee_schedule_no_update BEFORE UPDATE ON fee_schedule FOR EACH ROW
BEGIN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'append-only: UPDATE on fee_schedule is not allowed'; END//
CREATE TRIGGER trg_fee_schedule_no_delete BEFORE DELETE ON fee_schedule FOR EACH ROW
BEGIN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'append-only: DELETE on fee_schedule is not allowed'; END//

DELIMITER ;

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

DELIMITER //
-- E3/E4: one uniquely keyed charge counter; current-row conditional UPDATE
-- for each refund. No aggregate snapshot check and no same-table locking SELECT.
CREATE TRIGGER trg_payment_rules AFTER INSERT ON payment FOR EACH ROW
BEGIN
    IF NEW.charge_txn_id IS NULL THEN
        BEGIN
            DECLARE EXIT HANDLER FOR 1062
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'one charge per booking: booking already charged';
            INSERT INTO bl_charge_guard(charge_txn_id,booking_id,charge_cents)
            VALUES (NEW.txn_id,NEW.booking_id,NEW.amount_cents);
        END;
    ELSE
        UPDATE bl_charge_guard SET refunded_cents=refunded_cents+NEW.amount_cents
        WHERE charge_txn_id=NEW.charge_txn_id AND booking_id=NEW.booking_id
          AND charge_cents=NEW.charge_amount_cents AND NEW.amount_cents>0
          AND refunded_cents<=charge_cents-NEW.amount_cents;
        IF ROW_COUNT() <> 1 THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'refund cap: parent is not its original charge or cumulative cap exceeded';
        END IF;
    END IF;
END//

DELIMITER ;
