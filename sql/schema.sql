-- =====================================================================
-- Booking Ledger - schema.sql (portable core DDL, 24 tables)
-- Portable booking and double-entry ledger schema
-- Project: Booking Ledger (educational prototype)
--
-- Runs unchanged on PostgreSQL 13+, MySQL 8.0.16+, MariaDB 10.4+
-- and SQLite 3.25+. Portability rules used throughout this file:
--   * only INTEGER, SMALLINT, VARCHAR, CHAR, DATE and TIMESTAMP types;
--   * every key, foreign key and CHECK is a named table constraint
--     (MySQL ignores column-level REFERENCES clauses);
--   * no ON DELETE / ON UPDATE actions (MySQL forbids them on columns
--     used in CHECK constraints, and the ledger is append-only anyway);
--   * explicit integer keys instead of SERIAL / AUTO_INCREMENT;
--   * money is stored as integer EUR cents, never as floating point.
-- SQLite enforces foreign keys only after "PRAGMA foreign_keys = ON;"
-- (see optional/preamble_sqlite.sql). DBMS-specific hardening such as
-- triggers and partial indexes lives in sql/optional/.
--
-- Requirement ids R1-R16 refer to the Phase 1 requirements
-- specification. Constraint names: pk_ primary key, fk_ foreign key,
-- uq_ unique, ck_ check.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 0. Clean re-run: drop reporting views, the test table and all tables
--    (children before parents) so the script can be executed repeatedly.
-- ---------------------------------------------------------------------
DROP VIEW IF EXISTS mart_fact_ledger_line;
DROP VIEW IF EXISTS mart_fact_night;
DROP VIEW IF EXISTS mart_dim_guest;
DROP VIEW IF EXISTS mart_dim_listing;
DROP VIEW IF EXISTS mart_dim_date;
DROP VIEW IF EXISTS v_occupancy;
DROP VIEW IF EXISTS v_refund_reconciliation;
DROP VIEW IF EXISTS v_platform_fee_revenue;
DROP VIEW IF EXISTS v_host_income;
DROP VIEW IF EXISTS v_booking_settlement;
DROP TABLE IF EXISTS test_result;
DROP TABLE IF EXISTS review;
-- Optional operational counter (not a core ER entity) may exist from a hardened rebuild.
DROP TABLE IF EXISTS bl_charge_guard;
DROP TABLE IF EXISTS payout;
DROP TABLE IF EXISTS payment;
DROP TABLE IF EXISTS ledger_entry;
DROP TABLE IF EXISTS ledger_txn;
DROP TABLE IF EXISTS ledger_account;
DROP TABLE IF EXISTS night_claim;
DROP TABLE IF EXISTS booked_night;
DROP TABLE IF EXISTS booking;
DROP TABLE IF EXISTS fee_schedule;
DROP TABLE IF EXISTS nightly_offer;
DROP TABLE IF EXISTS rate_delegation;
DROP TABLE IF EXISTS rate_plan;
DROP TABLE IF EXISTS calendar_day;
DROP TABLE IF EXISTS listing_amenity;
DROP TABLE IF EXISTS amenity;
DROP TABLE IF EXISTS listing_photo;
DROP TABLE IF EXISTS listing;
DROP TABLE IF EXISTS location;
DROP TABLE IF EXISTS social_contact;
DROP TABLE IF EXISTS social_identity;
DROP TABLE IF EXISTS host_profile;
DROP TABLE IF EXISTS guest_profile;
DROP TABLE IF EXISTS app_user;

-- =====================================================================
-- A. Accounts, profiles and social identities (R1, R2)
-- =====================================================================

-- 1. app_user: one login identity per person, whatever roles it holds.
--    R1: the e-mail address is unique, so a person registers only once.
CREATE TABLE app_user (
    user_id       INTEGER      NOT NULL,
    email         VARCHAR(254) NOT NULL,
    display_name  VARCHAR(80)  NOT NULL,
    joined_at     TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT pk_app_user PRIMARY KEY (user_id),
    CONSTRAINT uq_app_user_email UNIQUE (email),
    CONSTRAINT ck_app_user_email CHECK (email LIKE '%_@_%._%'),
    CONSTRAINT ck_app_user_name CHECK (display_name <> '')
);

-- 2. guest_profile: optional 1:1 extension that qualifies a user to book.
--    R1: guests supply full name, phone, country and an introduction.
CREATE TABLE guest_profile (
    user_id       INTEGER      NOT NULL,
    full_name     VARCHAR(120) NOT NULL,
    phone         VARCHAR(32)  NOT NULL,
    home_country  CHAR(2)      NOT NULL,
    bio           VARCHAR(500) NOT NULL,
    CONSTRAINT pk_guest_profile PRIMARY KEY (user_id),
    CONSTRAINT fk_guest_profile_user FOREIGN KEY (user_id)
        REFERENCES app_user (user_id),
    CONSTRAINT ck_guest_profile_complete CHECK
        (full_name <> '' AND phone <> '' AND bio <> '' AND home_country <> '')
);

-- 3. host_profile: optional 1:1 extension that qualifies a user to host.
--    R1/R3: a host must provide a phone number and a profile photo.
CREATE TABLE host_profile (
    user_id       INTEGER      NOT NULL,
    phone         VARCHAR(32)  NOT NULL,
    photo_ref     VARCHAR(255) NOT NULL,
    bio           VARCHAR(500),
    CONSTRAINT pk_host_profile PRIMARY KEY (user_id),
    CONSTRAINT fk_host_profile_user FOREIGN KEY (user_id)
        REFERENCES app_user (user_id),
    CONSTRAINT ck_host_profile_complete CHECK (phone <> '' AND photo_ref <> '')
);

-- 4. social_identity: a linked account on a social network (R2).
--    One identity per (network, subject); a user links each network once.
CREATE TABLE social_identity (
    network       VARCHAR(32)  NOT NULL,
    subject       VARCHAR(96)  NOT NULL,
    user_id       INTEGER      NOT NULL,
    linked_at     TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT pk_social_identity PRIMARY KEY (network, subject),
    CONSTRAINT uq_social_identity_user_network UNIQUE (user_id, network),
    CONSTRAINT fk_social_identity_user FOREIGN KEY (user_id)
        REFERENCES app_user (user_id)
);

-- 5. social_contact: recursive M:N "knows" relationship on social_identity.
--    One row is one directed edge inside one network (R2: ratings are
--    shown only when written by a direct contact of the viewer).
CREATE TABLE social_contact (
    network       VARCHAR(32)  NOT NULL,
    from_subject  VARCHAR(96)  NOT NULL,
    to_subject    VARCHAR(96)  NOT NULL,
    CONSTRAINT pk_social_contact PRIMARY KEY (network, from_subject, to_subject),
    CONSTRAINT fk_social_contact_from FOREIGN KEY (network, from_subject)
        REFERENCES social_identity (network, subject),
    CONSTRAINT fk_social_contact_to FOREIGN KEY (network, to_subject)
        REFERENCES social_identity (network, subject),
    CONSTRAINT ck_social_contact_not_self CHECK (from_subject <> to_subject)
);

-- =====================================================================
-- B. Places, rentable units and their content (R3, R4)
-- =====================================================================

-- 6. location: recursive hierarchy country > region > city (R4).
--    A country is a root; every region and city has exactly one parent.
CREATE TABLE location (
    location_id   INTEGER      NOT NULL,
    parent_id     INTEGER,
    name          VARCHAR(100) NOT NULL,
    kind          VARCHAR(12)  NOT NULL,
    CONSTRAINT pk_location PRIMARY KEY (location_id),
    CONSTRAINT fk_location_parent FOREIGN KEY (parent_id)
        REFERENCES location (location_id),
    CONSTRAINT ck_location_kind CHECK (kind IN ('country', 'region', 'city')),
    CONSTRAINT ck_location_root CHECK
        ((kind = 'country' AND parent_id IS NULL)
      OR (kind <> 'country' AND parent_id IS NOT NULL)),
    CONSTRAINT ck_location_not_self CHECK (parent_id IS NULL OR parent_id <> location_id)
);

-- 7. listing: one independently rentable apartment or bedroom (R3).
CREATE TABLE listing (
    listing_id    INTEGER       NOT NULL,
    host_id       INTEGER       NOT NULL,
    location_id   INTEGER       NOT NULL,
    unit_kind     VARCHAR(12)   NOT NULL,
    title         VARCHAR(100)  NOT NULL,
    description   VARCHAR(1500) NOT NULL,
    capacity      SMALLINT      NOT NULL,
    state         VARCHAR(12)   NOT NULL,
    CONSTRAINT pk_listing PRIMARY KEY (listing_id),
    CONSTRAINT fk_listing_host FOREIGN KEY (host_id)
        REFERENCES host_profile (user_id),
    CONSTRAINT fk_listing_location FOREIGN KEY (location_id)
        REFERENCES location (location_id),
    CONSTRAINT ck_listing_unit_kind CHECK (unit_kind IN ('apartment', 'bedroom')),
    CONSTRAINT ck_listing_capacity CHECK (capacity BETWEEN 1 AND 16 AND capacity=ROUND(capacity,0)),
    CONSTRAINT ck_listing_state CHECK (state IN ('draft', 'published', 'retired')),
    CONSTRAINT ck_listing_title CHECK (title <> '')
);

-- 8. listing_photo: ordered photographs of a listing (R3).
CREATE TABLE listing_photo (
    photo_id      INTEGER      NOT NULL,
    listing_id    INTEGER      NOT NULL,
    image_ref     VARCHAR(255) NOT NULL,
    caption       VARCHAR(150) NOT NULL,
    sort_order    SMALLINT     NOT NULL,
    CONSTRAINT pk_listing_photo PRIMARY KEY (photo_id),
    CONSTRAINT uq_listing_photo_order UNIQUE (listing_id, sort_order),
    CONSTRAINT fk_listing_photo_listing FOREIGN KEY (listing_id)
        REFERENCES listing (listing_id),
    CONSTRAINT ck_listing_photo_order CHECK (sort_order BETWEEN 1 AND 32767 AND sort_order=ROUND(sort_order,0))
);

-- 9. amenity: reusable facility names such as "Wi-Fi" (R3).
CREATE TABLE amenity (
    amenity_id    INTEGER      NOT NULL,
    name          VARCHAR(80)  NOT NULL,
    CONSTRAINT pk_amenity PRIMARY KEY (amenity_id),
    CONSTRAINT uq_amenity_name UNIQUE (name)
);

-- 10. listing_amenity: M:N between listing and amenity (R3).
CREATE TABLE listing_amenity (
    listing_id    INTEGER      NOT NULL,
    amenity_id    INTEGER      NOT NULL,
    CONSTRAINT pk_listing_amenity PRIMARY KEY (listing_id, amenity_id),
    CONSTRAINT fk_listing_amenity_listing FOREIGN KEY (listing_id)
        REFERENCES listing (listing_id),
    CONSTRAINT fk_listing_amenity_amenity FOREIGN KEY (amenity_id)
        REFERENCES amenity (amenity_id)
);

-- =====================================================================
-- C. Calendar, prices and delegated pricing (R5, R6, R7)
-- =====================================================================

-- 11. calendar_day: one row per night (identified by its start date).
--     Shared date member of nightly_offer; date dimension of the mart.
CREATE TABLE calendar_day (
    stay_date     DATE         NOT NULL,
    holiday_name  VARCHAR(60),
    CONSTRAINT pk_calendar_day PRIMARY KEY (stay_date)
);

-- 12. rate_plan: reusable price terms such as Flexible or Weekly (R5).
CREATE TABLE rate_plan (
    plan_id       INTEGER      NOT NULL,
    name          VARCHAR(50)  NOT NULL,
    terms         VARCHAR(400) NOT NULL,
    min_nights    SMALLINT     NOT NULL,
    CONSTRAINT pk_rate_plan PRIMARY KEY (plan_id),
    CONSTRAINT uq_rate_plan_name UNIQUE (name),
    CONSTRAINT ck_rate_plan_min_nights CHECK (min_nights BETWEEN 1 AND 90 AND min_nights=ROUND(min_nights,0))
);

-- 13. rate_delegation: TERNARY relationship T2 = app_user x listing x
--     rate_plan (R6). A grant is valid only for the exact triple:
--     "Alex may edit Flexible on A" says nothing about Weekly on A.
CREATE TABLE rate_delegation (
    delegate_id   INTEGER      NOT NULL,
    listing_id    INTEGER      NOT NULL,
    plan_id       INTEGER      NOT NULL,
    granted_at    TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT pk_rate_delegation PRIMARY KEY (delegate_id, listing_id, plan_id),
    CONSTRAINT fk_rate_delegation_user FOREIGN KEY (delegate_id)
        REFERENCES app_user (user_id),
    CONSTRAINT fk_rate_delegation_listing FOREIGN KEY (listing_id)
        REFERENCES listing (listing_id),
    CONSTRAINT fk_rate_delegation_plan FOREIGN KEY (plan_id)
        REFERENCES rate_plan (plan_id)
);

-- 14. nightly_offer: TERNARY relationship T1 = listing x calendar_day x
--     rate_plan (R5). The advertised price belongs to the whole triple.
--     delegate_id records who set the price when it was not the owner;
--     the composite foreign key makes the database reject a price set by
--     a user without a grant for exactly this listing and plan (R6).
CREATE TABLE nightly_offer (
    listing_id    INTEGER      NOT NULL,
    stay_date     DATE         NOT NULL,
    plan_id       INTEGER      NOT NULL,
    price_cents   INTEGER      NOT NULL,
    delegate_id   INTEGER,
    CONSTRAINT pk_nightly_offer PRIMARY KEY (listing_id, stay_date, plan_id),
    CONSTRAINT fk_nightly_offer_listing FOREIGN KEY (listing_id)
        REFERENCES listing (listing_id),
    CONSTRAINT fk_nightly_offer_day FOREIGN KEY (stay_date)
        REFERENCES calendar_day (stay_date),
    CONSTRAINT fk_nightly_offer_plan FOREIGN KEY (plan_id)
        REFERENCES rate_plan (plan_id),
    CONSTRAINT fk_nightly_offer_grant FOREIGN KEY (delegate_id, listing_id, plan_id)
        REFERENCES rate_delegation (delegate_id, listing_id, plan_id),
    CONSTRAINT ck_nightly_offer_price CHECK (price_cents BETWEEN 1 AND 2147483647 AND price_cents=ROUND(price_cents,0))
);

-- 15. fee_schedule: dated platform fee revisions in basis points
--     (1200 bps = 12 %). A booking pins the revision in force when it
--     was made, so later changes never alter a past sale (R11).
CREATE TABLE fee_schedule (
    schedule_id   INTEGER      NOT NULL,
    valid_from    DATE         NOT NULL,
    guest_bps     SMALLINT     NOT NULL,
    host_bps      SMALLINT     NOT NULL,
    CONSTRAINT pk_fee_schedule PRIMARY KEY (schedule_id),
    CONSTRAINT uq_fee_schedule_valid_from UNIQUE (valid_from),
    CONSTRAINT ck_fee_schedule_guest_bps CHECK (guest_bps BETWEEN 0 AND 10000 AND guest_bps=ROUND(guest_bps,0)),
    CONSTRAINT ck_fee_schedule_host_bps CHECK (host_bps BETWEEN 0 AND 10000 AND host_bps=ROUND(host_bps,0))
);

-- =====================================================================
-- D. Reservations and inventory (R8, R9, R10)
-- =====================================================================

-- 16. booking: the reservation of one listing by one guest (R8).
--     check_out is the departure date and is not a reserved night.
--     uq_booking_listing exists only as the target of the composite
--     foreign keys from booked_night and night_claim.
CREATE TABLE booking (
    booking_id    INTEGER      NOT NULL,
    listing_id    INTEGER      NOT NULL,
    guest_id      INTEGER      NOT NULL,
    schedule_id   INTEGER      NOT NULL,
    booked_at     TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    check_in      DATE         NOT NULL,
    check_out     DATE         NOT NULL,
    party_size    SMALLINT     NOT NULL,
    state         VARCHAR(12)  NOT NULL,
    arrival_at    TIMESTAMP    NULL,
    departure_at  TIMESTAMP    NULL,
    CONSTRAINT pk_booking PRIMARY KEY (booking_id),
    CONSTRAINT uq_booking_listing UNIQUE (booking_id, listing_id),
    CONSTRAINT fk_booking_listing FOREIGN KEY (listing_id)
        REFERENCES listing (listing_id),
    CONSTRAINT fk_booking_guest FOREIGN KEY (guest_id)
        REFERENCES guest_profile (user_id),
    CONSTRAINT fk_booking_schedule FOREIGN KEY (schedule_id)
        REFERENCES fee_schedule (schedule_id),
    CONSTRAINT ck_booking_dates CHECK (check_out > check_in),
    CONSTRAINT ck_booking_party CHECK (party_size BETWEEN 1 AND 32767 AND party_size=ROUND(party_size,0)),
    CONSTRAINT ck_booking_state CHECK (state IN ('confirmed', 'cancelled', 'completed')),
    CONSTRAINT ck_booking_departure CHECK
        (departure_at IS NULL OR (arrival_at IS NOT NULL AND departure_at > arrival_at)),
    CONSTRAINT ck_booking_completed CHECK (state <> 'completed' OR departure_at IS NOT NULL),
    CONSTRAINT ck_booking_cancelled CHECK (state <> 'cancelled' OR arrival_at IS NULL)
);

-- 17. booked_night: one accepted night of a booking with its agreed
--     price (R8). It keeps the sale history after cancellation.
--     NORMALISATION NOTE: listing_id depends on booking_id alone, a
--     deliberate partial dependency. It is kept so that the foreign key
--     fk_booked_night_offer can prove that the night was really offered
--     for this listing, date and plan; fk_booked_night_booking makes a
--     copy that differs from booking.listing_id impossible.
CREATE TABLE booked_night (
    booking_id    INTEGER      NOT NULL,
    stay_date     DATE         NOT NULL,
    listing_id    INTEGER      NOT NULL,
    plan_id       INTEGER      NOT NULL,
    agreed_cents  INTEGER      NOT NULL,
    CONSTRAINT pk_booked_night PRIMARY KEY (booking_id, stay_date),
    CONSTRAINT fk_booked_night_booking FOREIGN KEY (booking_id, listing_id)
        REFERENCES booking (booking_id, listing_id),
    CONSTRAINT fk_booked_night_offer FOREIGN KEY (listing_id, stay_date, plan_id)
        REFERENCES nightly_offer (listing_id, stay_date, plan_id),
    CONSTRAINT ck_booked_night_price CHECK (agreed_cents BETWEEN 1 AND 2147483647 AND agreed_cents=ROUND(agreed_cents,0))
);

-- 18. night_claim: the ACTIVE hold on a listing for one night (R9).
--     The primary key (listing_id, stay_date) admits one claim per unit
--     and night across all bookings and price plans: a double booking is
--     a primary-key violation. Cancelling deletes the claims and keeps
--     the booked_night history (R10). uq_night_claim_night makes the
--     relationship to booked_night one-to-one.
CREATE TABLE night_claim (
    listing_id    INTEGER      NOT NULL,
    stay_date     DATE         NOT NULL,
    booking_id    INTEGER      NOT NULL,
    CONSTRAINT pk_night_claim PRIMARY KEY (listing_id, stay_date),
    CONSTRAINT uq_night_claim_night UNIQUE (booking_id, stay_date),
    CONSTRAINT fk_night_claim_night FOREIGN KEY (booking_id, stay_date)
        REFERENCES booked_night (booking_id, stay_date),
    CONSTRAINT fk_night_claim_booking FOREIGN KEY (booking_id, listing_id)
        REFERENCES booking (booking_id, listing_id)
);

-- =====================================================================
-- E. Money path: double-entry ledger (R11 - R14)
--    Sign convention: positive signed_cents = debit, negative = credit.
-- =====================================================================

-- 19. ledger_account: platform accounts (no host) and two accounts per
--     host (payable = platform owes host, receivable = host owes platform).
CREATE TABLE ledger_account (
    account_id    INTEGER      NOT NULL,
    account_code  VARCHAR(64)  NOT NULL,
    account_kind  VARCHAR(24)  NOT NULL,
    host_id       INTEGER,
    CONSTRAINT pk_ledger_account PRIMARY KEY (account_id),
    CONSTRAINT uq_ledger_account_code UNIQUE (account_code),
    CONSTRAINT uq_ledger_account_host_kind UNIQUE (host_id, account_kind),
    CONSTRAINT fk_ledger_account_host FOREIGN KEY (host_id)
        REFERENCES host_profile (user_id),
    CONSTRAINT ck_ledger_account_kind CHECK (account_kind IN
        ('platform_cash', 'fee_revenue', 'host_payable', 'host_receivable')),
    CONSTRAINT ck_ledger_account_owner CHECK
        ((account_kind IN ('host_payable', 'host_receivable') AND host_id IS NOT NULL)
      OR (account_kind IN ('platform_cash', 'fee_revenue') AND host_id IS NULL))
);

-- 20. ledger_txn: header of one business event (R14). event_key is the
--     idempotency key: replaying an event cannot post it twice.
CREATE TABLE ledger_txn (
    txn_id        INTEGER      NOT NULL,
    booking_id    INTEGER      NOT NULL,
    event_key     VARCHAR(96)  NOT NULL,
    kind          VARCHAR(16)  NOT NULL,
    posted_at     TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    currency      CHAR(3)      NOT NULL DEFAULT 'EUR',
    CONSTRAINT pk_ledger_txn PRIMARY KEY (txn_id),
    CONSTRAINT uq_ledger_txn_event_key UNIQUE (event_key),
    CONSTRAINT uq_ledger_txn_booking UNIQUE (txn_id, booking_id),
    CONSTRAINT fk_ledger_txn_booking FOREIGN KEY (booking_id)
        REFERENCES booking (booking_id),
    CONSTRAINT ck_ledger_txn_kind CHECK (kind IN
        ('charge', 'host_fee', 'payout', 'refund', 'recovery')),
    CONSTRAINT ck_ledger_txn_currency CHECK (currency = 'EUR')
);

-- 21. ledger_entry: signed lines of an event. Every event has at least
--     two nonzero lines that sum to zero (checked by tests T53 and, on
--     PostgreSQL, at commit by optional/postgres_extras.sql).
CREATE TABLE ledger_entry (
    txn_id        INTEGER      NOT NULL,
    line_no       SMALLINT     NOT NULL,
    account_id    INTEGER      NOT NULL,
    signed_cents  INTEGER      NOT NULL,
    CONSTRAINT pk_ledger_entry PRIMARY KEY (txn_id, line_no),
    CONSTRAINT fk_ledger_entry_txn FOREIGN KEY (txn_id)
        REFERENCES ledger_txn (txn_id),
    CONSTRAINT fk_ledger_entry_account FOREIGN KEY (account_id)
        REFERENCES ledger_account (account_id),
    CONSTRAINT ck_ledger_entry_line_no CHECK (line_no BETWEEN 1 AND 32767 AND line_no=ROUND(line_no,0)),
    CONSTRAINT ck_ledger_entry_nonzero CHECK (signed_cents BETWEEN -2147483648 AND 2147483647 AND signed_cents <> 0 AND signed_cents=ROUND(signed_cents,0))
);

-- 22. payment: processor record of a card charge or refund (R11, R13).
--     A charge has no charge_txn_id. A refund points to its charge on
--     the SAME booking and copies the charged amount through the
--     composite foreign key fk_payment_refunds, so ck_payment_refund_cap
--     can reject any single refund larger than the original charge.
CREATE TABLE payment (
    txn_id              INTEGER      NOT NULL,
    booking_id          INTEGER      NOT NULL,
    charge_txn_id       INTEGER,
    card_token          VARCHAR(80)  NOT NULL,
    processor_ref       VARCHAR(64)  NOT NULL,
    amount_cents        INTEGER      NOT NULL,
    charge_amount_cents INTEGER,
    CONSTRAINT pk_payment PRIMARY KEY (txn_id),
    CONSTRAINT uq_payment_processor_ref UNIQUE (processor_ref),
    CONSTRAINT uq_payment_charge_ref UNIQUE (txn_id, booking_id, amount_cents),
    CONSTRAINT fk_payment_txn FOREIGN KEY (txn_id, booking_id)
        REFERENCES ledger_txn (txn_id, booking_id),
    CONSTRAINT fk_payment_refunds FOREIGN KEY (charge_txn_id, booking_id, charge_amount_cents)
        REFERENCES payment (txn_id, booking_id, amount_cents),
    CONSTRAINT ck_payment_amount CHECK (amount_cents BETWEEN 1 AND 2147483647 AND amount_cents=ROUND(amount_cents,0)),
    CONSTRAINT ck_payment_refund_cap CHECK
        ((charge_txn_id IS NULL AND charge_amount_cents IS NULL)
      OR (charge_txn_id IS NOT NULL AND charge_amount_cents IS NOT NULL
          AND charge_amount_cents BETWEEN 1 AND 2147483647 AND charge_amount_cents=ROUND(charge_amount_cents,0)
          AND amount_cents <= charge_amount_cents))
);

-- 23. payout: the single bank transfer to the host for a booking (R12).
--     uq_payout_booking: one payout per booking.
CREATE TABLE payout (
    txn_id        INTEGER      NOT NULL,
    booking_id    INTEGER      NOT NULL,
    bank_ref      VARCHAR(64)  NOT NULL,
    amount_cents  INTEGER      NOT NULL,
    CONSTRAINT pk_payout PRIMARY KEY (txn_id),
    CONSTRAINT uq_payout_booking UNIQUE (booking_id),
    CONSTRAINT uq_payout_bank_ref UNIQUE (bank_ref),
    CONSTRAINT fk_payout_txn FOREIGN KEY (txn_id, booking_id)
        REFERENCES ledger_txn (txn_id, booking_id),
    CONSTRAINT ck_payout_amount CHECK (amount_cents BETWEEN 1 AND 2147483647 AND amount_cents=ROUND(amount_cents,0))
);

-- =====================================================================
-- F. Reviews (R15)
-- =====================================================================

-- 24. review: one participant rates the other once per completed stay.
CREATE TABLE review (
    review_id     INTEGER      NOT NULL,
    booking_id    INTEGER      NOT NULL,
    author_id     INTEGER      NOT NULL,
    subject_id    INTEGER      NOT NULL,
    stars         SMALLINT     NOT NULL,
    body          VARCHAR(800) NOT NULL,
    written_at    TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT pk_review PRIMARY KEY (review_id),
    CONSTRAINT uq_review_booking_author UNIQUE (booking_id, author_id),
    CONSTRAINT fk_review_booking FOREIGN KEY (booking_id)
        REFERENCES booking (booking_id),
    CONSTRAINT fk_review_author FOREIGN KEY (author_id)
        REFERENCES app_user (user_id),
    CONSTRAINT fk_review_subject FOREIGN KEY (subject_id)
        REFERENCES app_user (user_id),
    CONSTRAINT ck_review_stars CHECK (stars BETWEEN 1 AND 5 AND stars=ROUND(stars,0)),
    CONSTRAINT ck_review_not_self CHECK (author_id <> subject_id)
);
