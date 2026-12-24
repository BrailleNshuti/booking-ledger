#!/usr/bin/env python3
"""Generate sql/seed.sql for Booking Ledger (deterministic, stdlib only).

The output is a plain, portable INSERT script. Graders never need to run
this generator; it is kept so that the synthetic data can be reproduced
and reviewed. All money is computed in integer cents with ROUND_HALF_UP
per fee per night, exactly as requirement R11 states.

Usage:  python3 tools/generate_seed.py > sql/seed.sql
"""
import datetime as dt
import random
from decimal import Decimal, ROUND_HALF_UP

RNG = random.Random(20260316)
D = dt.date
out = []


def q(v):
    """Render a Python value as a portable SQL literal."""
    if v is None:
        return "NULL"
    if isinstance(v, (int,)):
        return str(v)
    if isinstance(v, dt.datetime):
        return "'" + v.strftime("%Y-%m-%d %H:%M:%S") + "'"
    if isinstance(v, dt.date):
        return "'" + v.isoformat() + "'"
    s = str(v).replace("'", "''")
    assert all(ord(c) < 128 for c in s), s
    return "'" + s + "'"


TABLE_ROWS = {}


def insert(table, cols, rows, comment):
    TABLE_ROWS[table] = len(rows)
    out.append("")
    out.append("-- " + table + ": " + comment + " (" + str(len(rows)) + " rows)")
    out.append("INSERT INTO " + table + " (" + ", ".join(cols) + ") VALUES")
    lines = ["    (" + ", ".join(q(v) for v in r) + ")" for r in rows]
    out.append(",\n".join(lines) + ";")


def fee(cents, bps):
    return int((Decimal(cents) * Decimal(bps) / Decimal(10000)).quantize(Decimal(1), rounding=ROUND_HALF_UP))


def ts(s):
    return dt.datetime.strptime(s, "%Y-%m-%d %H:%M")


# ---------------------------------------------------------------- users
FIRST = ["Hanna", "Jonas", "Lea", "Felix", "Mia", "Lukas", "Emma", "Paul", "Sofia", "Noah",
         "Clara", "Elias", "Ines", "Tiago", "Marta", "Pablo", "Lucia", "Daan", "Sanne", "Bram",
         "Femke", "Joao", "Rita", "Mateo", "Carmen", "Nora", "Omar", "Yara", "Ben", "Alex",
         "Sam", "Lina", "Tom", "Eva", "Max", "Zoe"]
LAST = ["Weber", "Fischer", "Wagner", "Becker", "Hoffmann", "Schulz", "Koch", "Richter", "Klein",
        "Wolf", "Neumann", "Braun", "Silva", "Santos", "Costa", "Garcia", "Lopez", "de Vries",
        "Jansen", "Bakker", "Visser", "Pereira", "Ferreira", "Martin", "Ruiz", "Kaya", "Haddad",
        "Nasser", "Schmitt", "Keller", "Brandt", "Vogel", "Kraus", "Lang", "Roth", "Franke"]
N_USERS = 36
users = []
for i in range(1, N_USERS + 1):
    fn, ln = FIRST[i - 1], LAST[i - 1]
    email = (fn + "." + ln).lower().replace(" ", "") + "@example.org"
    joined = dt.datetime(2025, 1, 6, 9, 0) + dt.timedelta(days=7 * i, hours=i % 9)
    users.append((i, email, fn + " " + ln[0] + ".", joined))
NAME = {u[0]: FIRST[u[0] - 1] + " " + LAST[u[0] - 1] for u in users}

HOSTS = list(range(1, 23))      # users 1-22 host
GUESTS = list(range(15, 37))    # users 15-36 guest (15-22 hold both roles)
COUNTRY_OF_GUEST = ["DE", "NL", "PT", "ES", "FR", "BE", "AT", "IT"]

# ---------------------------------------------------------------- location
locs = []   # (id, parent, name, kind)
tree = [("Germany", [("North Rhine-Westphalia", ["Bonn", "Cologne"]), ("Bavaria", ["Munich", "Nuremberg"])]),
        ("Netherlands", [("North Holland", ["Amsterdam", "Haarlem"]), ("Utrecht Province", ["Utrecht", "Amersfoort"])]),
        ("Portugal", [("Lisbon District", ["Lisbon", "Sintra"]), ("Porto District", ["Porto", "Braga"])]),
        ("Spain", [("Catalonia", ["Barcelona", "Girona"]), ("Andalusia", ["Seville", "Malaga"])])]
lid = 0
CITY_IDS = {}
for country, regions in tree:
    lid += 1
    cid = lid
    locs.append((cid, None, country, "country"))
    for region, cities in regions:
        lid += 1
        rid = lid
        locs.append((rid, cid, region, "region"))
        for city in cities:
            lid += 1
            locs.append((lid, rid, city, "city"))
            CITY_IDS[city] = lid
CITY_LIST = list(CITY_IDS)

# ---------------------------------------------------------------- listings
# listing k (1..22) owned by host k; 23 by host 3 (retired), 24 by host 4 (draft)
TITLES = ["Rhine view apartment", "Cathedral quarter flat", "Old town studio", "Garden bedroom",
          "Canal house loft", "Bright attic room", "Harbour apartment", "Tiled patio flat",
          "University quarter room", "Riverside duplex", "Market square flat", "Quiet courtyard room",
          "Seaside apartment", "Hilltop bedroom", "Design loft", "Family apartment",
          "Park view room", "Gallery flat", "Station studio", "Vineyard cottage room",
          "Rooftop apartment", "Bookshop flat", "Former bakery loft", "Workshop studio"]
listings = []
BASE_PRICE = {}
CAPACITY = {}
LISTING_HOST = {}
for k in range(1, 25):
    host = k if k <= 22 else (3 if k == 23 else 4)
    city = "Bonn" if k == 1 else ("Cologne" if k == 2 else CITY_LIST[(k * 5) % len(CITY_LIST)])
    kind = "bedroom" if k % 4 == 0 else "apartment"
    cap = 2 if kind == "bedroom" else 2 + (k % 4)
    state = "published" if k <= 22 else ("retired" if k == 23 else "draft")
    price = 10000 if k in (1, 2) else 6500 + 250 * ((k * 7) % 31)
    BASE_PRICE[k], CAPACITY[k], LISTING_HOST[k] = price, cap, host
    desc = ("Synthetic listing in " + city + ": " + TITLES[k - 1].lower() +
            " for up to " + str(cap) + " guests, self check-in, no smoking.")
    listings.append((k, host, CITY_IDS[city], kind, TITLES[k - 1], desc, cap, state))

# ---------------------------------------------------------------- photos
photos = []
pid = 0
for k in range(1, 24):            # draft listing 24 has no photo yet
    for pos in range(1, 2 + (k % 2)):
        pid += 1
        photos.append((pid, k, "img/listing-%02d-%d.jpg" % (k, pos),
                       ("Living area" if pos == 1 else "Bedroom") + " of listing " + str(k), pos))

AMENITIES = ["Wi-Fi", "Kitchen", "Washing machine", "Dryer", "Air conditioning", "Heating",
             "Dedicated workspace", "TV", "Hair dryer", "Iron", "Free parking", "EV charger",
             "Balcony", "Garden", "Elevator", "Crib", "Self check-in", "Smoke alarm",
             "First aid kit", "Bike storage", "Dishwasher", "Coffee machine"]
amenities = [(i + 1, a) for i, a in enumerate(AMENITIES)]
listing_amenity = []
for k in range(1, 25):
    chosen = sorted(set([1, 6, 18] + RNG.sample(range(2, 23), 2)))
    for a in chosen:
        listing_amenity.append((k, a))

# ---------------------------------------------------------------- calendar
start, end = D(2026, 3, 1), D(2026, 4, 30)
HOLIDAYS = {D(2026, 4, 3): "Good Friday", D(2026, 4, 5): "Easter Sunday", D(2026, 4, 6): "Easter Monday"}
days = []
d = start
while d <= end:
    days.append((d, HOLIDAYS.get(d)))
    d += dt.timedelta(days=1)
ALL_DATES = [x[0] for x in days]

PLANS = [("Flexible", "Full refund up to 5 days before check-in.", 1),
         ("Weekly", "Discounted rate for stays of 7 nights or more.", 7),
         ("Monthly", "Discounted rate for stays of 28 nights or more.", 28),
         ("Non-refundable", "Lower price, no refund after booking.", 1),
         ("Early bird", "Booked at least 60 days ahead.", 1),
         ("Last minute", "Booked at most 3 days ahead.", 1),
         ("Weekend", "Friday and Saturday nights.", 2),
         ("Business", "Invoice with company details, workspace guaranteed.", 1),
         ("Family", "Crib and high chair included.", 2),
         ("Long stay", "Cleaning every 7 days included.", 14),
         ("Student", "Valid student card required at check-in.", 3),
         ("Senior", "Guests aged 65 and over.", 1),
         ("Member", "Repeat guests with at least one completed stay.", 1),
         ("Off-peak", "Selected low-season nights.", 1),
         ("Peak season", "Trade fair and holiday nights.", 2),
         ("Holiday", "Public holiday nights.", 1),
         ("Mid-week", "Monday to Thursday nights.", 2),
         ("Pet friendly", "One pet allowed, extra cleaning included.", 1),
         ("Romantic package", "Flowers and late check-out.", 2),
         ("Breakfast included", "Breakfast basket delivered daily.", 1)]
plans = [(i + 1, p[0], p[1], p[2]) for i, p in enumerate(PLANS)]
P = {p[1]: p[0] for p in plans}
FLEX, WEEKLY, NONREF = P["Flexible"], P["Weekly"], P["Non-refundable"]

# ---------------------------------------------------------------- delegations (T2)
ALEX, SAM = 30, 31
deleg = [(ALEX, 1, FLEX, ts("2026-02-01 09:00")),     # Alex: Flexible on A
         (ALEX, 2, WEEKLY, ts("2026-02-01 09:05")),   # Alex: Weekly on B
         (SAM, 1, WEEKLY, ts("2026-02-02 10:00"))]    # Sam: Weekly on A
for i, k in enumerate(range(3, 21)):
    delegate = 32 + (i % 5)
    deleg.append((delegate, k, FLEX if i % 3 else NONREF, ts("2026-02-03 09:00") + dt.timedelta(hours=i)))
DELEG = set((a, b, c) for a, b, c, _ in deleg)

# ---------------------------------------------------------------- offers (T1)
offers = {}   # (listing, date, plan) -> [price, delegate]
for k in range(1, 23):
    for d in ALL_DATES:
        offers[(k, d, FLEX)] = [BASE_PRICE[k], None]
# T1 fixture: A (=listing 1) offers Weekly on Tuesday 17 March only,
# B (=listing 2) offers Weekly on Monday 16 March.
offers[(1, D(2026, 3, 17), WEEKLY)] = [9000, SAM]
offers[(2, D(2026, 3, 16), WEEKLY)] = [9000, ALEX]
for d in [D(2026, 3, 16), D(2026, 3, 17), D(2026, 3, 18), D(2026, 3, 19)]:
    offers[(1, d, FLEX)][1] = ALEX
# Non-refundable offers on some listings (some priced by delegates)
for k in range(3, 23):
    for d in ALL_DATES[::3]:
        offers[(k, d, NONREF)] = [fee(BASE_PRICE[k], 8500), None]
for (a, k, p) in DELEG:
    if k >= 3:
        for d in ALL_DATES[:10]:
            if (k, d, p) in offers:
                offers[(k, d, p)][1] = a
for k in (3, 5, 7):
    for d in ALL_DATES[20:27]:
        offers[(k, d, WEEKLY)] = [fee(BASE_PRICE[k], 9000), None]

# ---------------------------------------------------------------- fee schedule
fees = []
sid = 0
y, m = 2024, 5
guest_bps_seq = [600, 650, 700, 700, 750, 800, 800, 850, 900, 900, 950,
                 1000, 1000, 1000, 1050, 1050, 1100, 1100, 1100, 1100, 1200]
while (y, m) <= (2026, 1):
    sid += 1
    fees.append((sid, D(y, m, 1), guest_bps_seq[sid - 1], 300))
    m += 1
    if m == 13:
        y, m = y + 1, 1


def schedule_for(booked_at):
    best = None
    for f in fees:
        if f[1] <= booked_at.date():
            best = f
    return best


# ---------------------------------------------------------------- bookings
# (id, listing, guest, plan, check_in, nights, booked_at, state, arrival, departure, party,
#  refunds [(posted_at, room_cents)], recoveries [(posted_at, cents)], cancelled_at)
B = []


def add(bid, k, g, plan, ci, n, booked, state, arr=None, dep=None, party=2, refunds=(), recov=(), cancelled=None):
    B.append(dict(id=bid, listing=k, guest=g, plan=plan, ci=ci, n=n, booked=booked, state=state,
                  arr=arr, dep=dep, party=party, refunds=list(refunds), recov=list(recov), cancelled=cancelled))


# Worked example B1: 2 x EUR 100, refund EUR 112 (one night) after payout, then recovery 97
add(1, 1, 20, FLEX, D(2026, 3, 16), 2, ts("2026-03-01 10:00"), "completed",
    ts("2026-03-16 15:00"), ts("2026-03-18 10:00"), 2,
    refunds=[(ts("2026-03-20 09:00"), 10000)], recov=[(ts("2026-03-27 09:00"), 9700)])
# B2: same numbers, two refunds of EUR 56 (half a night each), no recovery yet
add(2, 2, 21, FLEX, D(2026, 3, 16), 2, ts("2026-03-02 11:00"), "completed",
    ts("2026-03-16 16:30"), ts("2026-03-18 09:30"), 2,
    refunds=[(ts("2026-03-21 10:00"), 5000), (ts("2026-03-23 10:00"), 5000)])
# B3 cancelled before arrival (full refund), B4 rebooks the released nights
add(3, 1, 22, FLEX, D(2026, 4, 6), 2, ts("2026-03-05 12:00"), "cancelled", party=2,
    refunds=[(ts("2026-03-10 08:00"), 20000)], cancelled=ts("2026-03-10 08:00"))
add(4, 1, 23, FLEX, D(2026, 4, 6), 2, ts("2026-03-12 18:00"), "confirmed", party=3)
# B5, B6: earlier stays on listing 1 (B5 booked under the December 2025 fee revision)
add(5, 1, 25, FLEX, D(2026, 3, 5), 2, ts("2025-12-15 20:00"), "completed",
    ts("2026-03-05 14:00"), ts("2026-03-07 10:00"), 1)
add(6, 1, 26, FLEX, D(2026, 3, 9), 2, ts("2026-02-10 08:30"), "completed",
    ts("2026-03-09 17:45"), ts("2026-03-11 11:00"), 2)
# B7-B24: completed March stays on listings 3-20
for i, k in enumerate(range(3, 21)):
    bid = 7 + i
    ci = D(2026, 3, 2) + dt.timedelta(days=(i * 3) % 20)
    n = 1 + (i % 4)
    plan = NONREF if (k, ci, NONREF) in offers and all((k, ci + dt.timedelta(days=j), NONREF) in offers for j in range(n)) else FLEX
    g = 15 + ((i * 7) % 22)
    if LISTING_HOST[k] == g:
        g = 36 - (i % 5)
    booked = ts("2026-02-01 08:00") + dt.timedelta(days=i, hours=i)
    arr = dt.datetime.combine(ci, dt.time(14 + (i % 6), 15))
    dep = dt.datetime.combine(ci + dt.timedelta(days=n), dt.time(10, 0))
    add(bid, k, g, plan, ci, n, booked, "completed", arr, dep, min(CAPACITY[k], 1 + (i % 3)))
# B25-B28: confirmed future stays (charged, no arrival yet)
for i, k in enumerate([21, 22, 3, 5]):
    add(25 + i, k, 27 + i, FLEX, D(2026, 4, 12) + dt.timedelta(days=2 * i), 2 + (i % 2),
        ts("2026-03-20 09:00") + dt.timedelta(days=i), "confirmed", party=min(CAPACITY[k], 2))
# B29-B31: cancelled before arrival with a full refund
for i, k in enumerate([6, 7, 8]):
    add(29 + i, k, 32 + i, FLEX, D(2026, 4, 20), 3, ts("2026-03-15 10:00") + dt.timedelta(days=i),
        "cancelled", party=min(CAPACITY[k], 2),
        refunds=[(ts("2026-03-25 10:00") + dt.timedelta(days=i), 3 * BASE_PRICE[k])],
        cancelled=ts("2026-03-25 10:00") + dt.timedelta(days=i))
# B32: a second completed stay on listing 2, booked under the Weekly-free Flexible plan
add(32, 2, 35, FLEX, D(2026, 3, 23), 3, ts("2026-03-03 09:00"), "completed",
    ts("2026-03-23 15:30"), ts("2026-03-26 10:00"), 2)

# ---------------------------------------------------------------- derive nights, claims, ledger
bookings, nights, claims = [], [], []
accounts = [(1, "PLATFORM-CASH", "platform_cash", None), (2, "PLATFORM-FEE-REVENUE", "fee_revenue", None)]
ACC = {}
for h in HOSTS:
    accounts.append((1 + 2 * h, "HOST-%02d-PAYABLE" % h, "host_payable", h))
    accounts.append((2 + 2 * h, "HOST-%02d-RECEIVABLE" % h, "host_receivable", h))
    ACC[(h, "payable")] = 1 + 2 * h
    ACC[(h, "receivable")] = 2 + 2 * h
CASH, FEEREV = 1, 2

txns, entries, payments, payouts = [], [], [], []
txn_id = 0
claimed = {}


def post(booking_id, key, kind, at, lines):
    global txn_id
    txn_id += 1
    assert sum(c for _, c in lines) == 0, (key, lines)
    assert len(lines) >= 2 and all(c != 0 for _, c in lines)
    txns.append((txn_id, booking_id, key, kind, at, "EUR"))
    for i, (acc, c) in enumerate(lines, 1):
        entries.append((txn_id, i, acc, c))
    return txn_id


SETTLEMENT = {}
for b in B:
    k = b["listing"]
    sched = schedule_for(b["booked"])
    host = LISTING_HOST[k]
    assert b["guest"] != host, b
    assert b["party"] <= CAPACITY[k]
    co = b["ci"] + dt.timedelta(days=b["n"])
    bookings.append((b["id"], k, b["guest"], sched[0], b["booked"], b["ci"], co, b["party"], b["state"],
                     b["arr"], b["dep"]))
    room = gfee = hfee = 0
    for j in range(b["n"]):
        d = b["ci"] + dt.timedelta(days=j)
        price = offers[(k, d, b["plan"])][0]
        nights.append((b["id"], d, k, b["plan"], price))
        room += price
        gfee += fee(price, sched[2])
        hfee += fee(price, sched[3])
        if b["state"] != "cancelled":
            assert (k, d) not in claimed, ("overlap", b["id"], k, d)
            claimed[(k, d)] = b["id"]
            claims.append((k, d, b["id"]))
    total = room + gfee
    pay, recv = ACC[(host, "payable")], ACC[(host, "receivable")]
    tag = "B%04d" % b["id"]
    t_charge = post(b["id"], tag + "-charge", "charge", b["booked"] + dt.timedelta(seconds=5),
                    [(CASH, total), (pay, -room), (FEEREV, -gfee)])
    token = "tok_synthetic_%04d" % b["guest"]
    payments.append((t_charge, b["id"], None, token, "pi_synthetic_%06d" % t_charge, total, None))
    post(b["id"], tag + "-host_fee", "host_fee", b["booked"] + dt.timedelta(seconds=6),
         [(pay, hfee), (FEEREV, -hfee)])
    payable_balance = room - hfee        # what the platform owes the host
    paid_out = 0
    events = []
    if b["arr"] is not None:
        events.append((b["arr"] + dt.timedelta(hours=25), "payout", None))
    for r_at, r_room in b["refunds"]:
        events.append((r_at, "refund", r_room))
    for c_at, c_amt in b["recov"]:
        events.append((c_at, "recovery", c_amt))
    events.sort(key=lambda e: e[0])
    n_ref = n_rec = 0
    ref_room = ref_g = ref_h = 0
    receivable = 0
    for at, kind, val in events:
        if kind == "payout":
            amt = payable_balance
            t = post(b["id"], tag + "-payout", "payout", at, [(pay, amt), (CASH, -amt)])
            payouts.append((t, b["id"], "tr_synthetic_%06d" % t, amt))
            paid_out += amt
            payable_balance = 0
        elif kind == "refund":
            n_ref += 1
            ref_room += val
            assert ref_room <= room, ("refund exceeds room", b["id"])
            if ref_room == room:          # final reversal absorbs the rounding residual
                r_g, r_h = gfee - ref_g, hfee - ref_h
            else:                         # proportional, rounded half up, capped per fee
                r_g = min(fee(val, sched[2]), gfee - ref_g)
                r_h = min(fee(val, sched[3]), hfee - ref_h)
            ref_g += r_g
            ref_h += r_h
            refund_total = val + r_g
            host_share = val - r_h
            lines = [(CASH, -refund_total), (FEEREV, r_g), (FEEREV, r_h)]
            if payable_balance >= host_share:
                lines.append((pay, host_share))
                payable_balance -= host_share
            else:
                assert payable_balance == 0
                lines.append((recv, host_share))
                receivable += host_share
            t = post(b["id"], tag + "-refund-%d" % n_ref, "refund", at, lines)
            payments.append((t, b["id"], t_charge, token, "pi_synthetic_%06d" % t, refund_total, total))
        else:
            n_rec += 1
            assert val <= receivable
            post(b["id"], tag + "-recovery-%d" % n_rec, "recovery", at, [(CASH, val), (recv, -val)])
            receivable -= val
    SETTLEMENT[b["id"]] = dict(total=total, room=room, gfee=gfee, hfee=hfee, paid_out=paid_out,
                               receivable=receivable)

# Worked-example assertions (generator refuses to write inconsistent data)
s1 = SETTLEMENT[1]
assert (s1["total"], s1["room"] - s1["hfee"], s1["gfee"] + s1["hfee"]) == (22400, 19400, 3000)
assert s1["paid_out"] == 19400 and s1["receivable"] == 0
s2 = SETTLEMENT[2]
assert s2["paid_out"] == 19400 and s2["receivable"] == 9700

# ---------------------------------------------------------------- reviews
reviews = []
rid = 0
for b in B:
    if b["state"] != "completed":
        continue
    host = LISTING_HOST[b["listing"]]
    rid += 1
    stars = 5 if b["id"] in (5, 6) else (4 if b["id"] == 1 else 3 + (b["id"] % 3))
    reviews.append((rid, b["id"], b["guest"], host, stars,
                    "Guest review of stay B%04d: clean, as described." % b["id"],
                    b["dep"] + dt.timedelta(days=1)))
    if b["id"] % 2 == 0 or b["id"] == 1:
        rid += 1
        reviews.append((rid, b["id"], host, b["guest"], 5 if b["id"] % 4 else 4,
                        "Host review of guest for B%04d: friendly and tidy." % b["id"],
                        b["dep"] + dt.timedelta(days=2)))
# B1 guest (user 20) gives 3 stars, B5 (25) and B6 (26) give 5 -> contacts filter matters
reviews = [(r[0], r[1], r[2], r[3], 3 if (r[1] == 1 and r[2] == 20) else r[4], r[5], r[6]) for r in reviews]

# ---------------------------------------------------------------- social
social_users = list(range(15, 37)) + [1, 2]
idents = []
for u in social_users:
    idents.append(("facebook", "fb_%05d" % (10000 + u), u, ts("2026-01-10 12:00") + dt.timedelta(hours=u)))
for u in range(1, 7):
    if u not in (1, 2):
        idents.append(("linkedin", "li_%05d" % (20000 + u), u, ts("2026-01-12 12:00") + dt.timedelta(hours=u)))
FB = {u: "fb_%05d" % (10000 + u) for u in social_users}
contacts = set()
# viewer 33 knows the authors of B5 (25) and B6 (26) but NOT the B1 guest (20)
contacts |= {(33, 25), (33, 26), (25, 33), (26, 33)}
ring = list(range(15, 37))
for i, u in enumerate(ring):
    v = ring[(i + 3) % len(ring)]
    if not (u == 33 and v == 20) and u != v:
        contacts.add((u, v))
contacts.discard((33, 20))
contacts = sorted(contacts)
social_contacts = [("facebook", FB[a], FB[b]) for a, b in contacts]
LI = [r for r in idents if r[0] == "linkedin"]
social_contacts += [("linkedin", LI[0][1], LI[1][1]), ("linkedin", LI[1][1], LI[0][1])]

# ---------------------------------------------------------------- profiles
guest_profiles = []
for u in GUESTS:
    guest_profiles.append((u, NAME[u], "+49 30 5550%03d" % u, COUNTRY_OF_GUEST[u % 8],
                           "Synthetic guest " + NAME[u].split()[0] + ", travels for work and city trips."))
host_profiles = []
for u in HOSTS:
    host_profiles.append((u, "+49 228 5551%03d" % u, "img/host-%02d.jpg" % u,
                          None if u % 5 == 0 else "Synthetic host " + NAME[u].split()[0] + ", replies within a day."))

# ---------------------------------------------------------------- write
out.append("-- =====================================================================")
out.append("-- Booking Ledger - seed.sql (synthetic data, generated by tools/generate_seed.py)")
out.append("-- Project: Booking Ledger (educational prototype)")
out.append("-- Load after schema.sql. Portable INSERT statements only; all names,")
out.append("-- e-mail addresses, card tokens and bank references are fictitious.")
out.append("-- Named fixtures used by tests.sql:")
out.append("--   listing 1 = A (Bonn), listing 2 = B (Cologne); user 30 = Alex, 31 = Sam")
out.append("--   booking 1: 2 x EUR 100, guest pays 224, host paid 194, refund 112 after")
out.append("--              payout, recovery 97 (worked example)")
out.append("--   booking 2: same stay, two refunds of EUR 56 (payout must count once)")
out.append("--   booking 3: cancelled, its nights rebooked by booking 4")
out.append("-- =====================================================================")
out.append("")
out.append("-- One transaction: the whole seed loads completely or not at all.")
out.append("BEGIN;")
insert("app_user", ["user_id", "email", "display_name", "joined_at"], users, "registered people")
insert("guest_profile", ["user_id", "full_name", "phone", "home_country", "bio"], guest_profiles,
       "users 15-36 can book")
insert("host_profile", ["user_id", "phone", "photo_ref", "bio"], host_profiles, "users 1-22 can host")
insert("social_identity", ["network", "subject", "user_id", "linked_at"], idents, "linked social accounts")
insert("social_contact", ["network", "from_subject", "to_subject"], social_contacts, "directed contact edges")
insert("location", ["location_id", "parent_id", "name", "kind"], locs, "4 countries > 8 regions > 16 cities")
insert("listing", ["listing_id", "host_id", "location_id", "unit_kind", "title", "description", "capacity", "state"],
       listings, "22 published, 1 retired, 1 draft")
insert("listing_photo", ["photo_id", "listing_id", "image_ref", "caption", "sort_order"], photos,
       "draft listing 24 has no photo")
insert("amenity", ["amenity_id", "name"], amenities, "facility catalogue")
insert("listing_amenity", ["listing_id", "amenity_id"], listing_amenity, "facilities per listing")
insert("calendar_day", ["stay_date", "holiday_name"], days, "1 March - 30 April 2026")
insert("rate_plan", ["plan_id", "name", "terms", "min_nights"], plans, "price plan catalogue")
insert("rate_delegation", ["delegate_id", "listing_id", "plan_id", "granted_at"], sorted(deleg),
       "ternary T2 grants; Alex: Flexible on A and Weekly on B, Sam: Weekly on A")
offer_rows = [(k, d, p, v[0], v[1]) for (k, d, p), v in sorted(offers.items())]
insert("nightly_offer", ["listing_id", "stay_date", "plan_id", "price_cents", "delegate_id"], offer_rows,
       "ternary T1 prices; A offers Weekly only on 17 March, B offers Weekly on 16 March")
insert("fee_schedule", ["schedule_id", "valid_from", "guest_bps", "host_bps"], fees,
       "monthly fee revisions; 1200/300 bps from 2026-01-01")
insert("booking", ["booking_id", "listing_id", "guest_id", "schedule_id", "booked_at", "check_in", "check_out",
                   "party_size", "state", "arrival_at", "departure_at"], bookings, "reservations")
insert("booked_night", ["booking_id", "stay_date", "listing_id", "plan_id", "agreed_cents"], nights,
       "accepted nights incl. cancelled history")
insert("night_claim", ["listing_id", "stay_date", "booking_id"], claims, "active holds; cancelled bookings hold none")
insert("ledger_account", ["account_id", "account_code", "account_kind", "host_id"], accounts,
       "2 platform accounts + payable/receivable per host")
insert("ledger_txn", ["txn_id", "booking_id", "event_key", "kind", "posted_at", "currency"], txns,
       "business events")
insert("ledger_entry", ["txn_id", "line_no", "account_id", "signed_cents"], entries,
       "signed lines, debit > 0, credit < 0")
insert("payment", ["txn_id", "booking_id", "charge_txn_id", "card_token", "processor_ref", "amount_cents",
                   "charge_amount_cents"], payments, "card charges and refunds")
insert("payout", ["txn_id", "booking_id", "bank_ref", "amount_cents"], payouts, "host transfers")
insert("review", ["review_id", "booking_id", "author_id", "subject_id", "stars", "body", "written_at"], reviews,
       "mutual ratings after completed stays")
out.append("")
out.append("COMMIT;")
out.append("")
assert all(n >= 20 for n in TABLE_ROWS.values()), TABLE_ROWS
assert len(TABLE_ROWS) == 24
print("\n".join(out))
