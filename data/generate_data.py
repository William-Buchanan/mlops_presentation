"""
Peachtree Outfitters — synthetic retail dataset for the
"Correct, but Wrong" semantic/ontology layer demo.

Fictional company: an outdoor-gear retailer headquartered in Atlanta with
stores across the Southeast, a web store, and a small wholesale channel.

The data is deliberately seeded with the traps that real warehouses have:
  * total_amount includes tax and shipping (tempting, but not revenue)
  * cancelled / returned / TEST orders sit in the same table
  * a QA load test in Sep 2026 wrote large fake orders, many marked COMPLETE
  * customers.account_status is a stale CRM flag nobody maintains
  * the fiscal year starts Feb 1 (FY2026 = Feb 1 2026 – Jan 31 2027)
  * "Atlanta" the city != "Atlanta Metro" the market; a new Alpharetta store
    (opened 2026-03-14) pulled suburban shoppers away from Buckhead
  * there is no cost data at all, so margin cannot be computed

Run:  python generate_data.py      (stdlib only; deterministic, seed 11)
Out:  ./csv/*.csv, ./peachtree.db (SQLite), ./bundle.json (for the web demo)
"""
import csv
import datetime as dt
import json
import math
import os
import random
import sqlite3

SEED = int(os.environ.get("PT_SEED", "11"))
rng = random.Random(SEED)
HERE = os.path.dirname(os.path.abspath(__file__))

DATA_START = dt.date(2024, 2, 1)   # start of FY2024
AS_OF = dt.date(2026, 11, 30)      # "today" for every demo question
ALP_OPEN = dt.date(2026, 3, 14)    # Alpharetta Avalon store opening

# ---------------------------------------------------------------- reference
MARKETS = [
    ("M01", "Atlanta Metro"), ("M02", "Athens"), ("M03", "Chattanooga"),
    ("M04", "Nashville"), ("M05", "Charlotte"), ("M06", "Birmingham"),
]

# city, state, market_id (None = no store market, web only), weight for new customers
CITIES = [
    ("Atlanta", "GA", "M01", .16), ("Decatur", "GA", "M01", .06),
    ("Marietta", "GA", "M01", .07), ("Smyrna", "GA", "M01", .04),
    ("Alpharetta", "GA", "M01", .06), ("Roswell", "GA", "M01", .04),
    ("Sandy Springs", "GA", "M01", .05), ("Athens", "GA", "M02", .06),
    ("Chattanooga", "TN", "M03", .07), ("Nashville", "TN", "M04", .10),
    ("Franklin", "TN", "M04", .03), ("Charlotte", "NC", "M05", .11),
    ("Birmingham", "AL", "M06", .08), ("Savannah", "GA", None, .04),
    ("Greenville", "SC", None, .03),
]
NORTH_SUBURBS = {"Alpharetta", "Roswell", "Sandy Springs"}
TAX = {"GA": .08, "TN": .095, "NC": .0725, "AL": .09, "SC": .07}

STORES = [
    # store_id, store_name, city, state, market_id, opened_date
    ("S01", "Ponce City Market", "Atlanta", "GA", "M01", "2017-05-01"),
    ("S02", "Buckhead", "Atlanta", "GA", "M01", "2015-09-12"),
    ("S03", "Decatur Square", "Decatur", "GA", "M01", "2019-04-20"),
    ("S04", "Marietta Square", "Marietta", "GA", "M01", "2018-10-06"),
    ("S05", "Alpharetta Avalon", "Alpharetta", "GA", "M01", ALP_OPEN.isoformat()),
    ("S06", "Athens Downtown", "Athens", "GA", "M02", "2020-08-15"),
    ("S07", "Chattanooga Northshore", "Chattanooga", "TN", "M03", "2016-03-19"),
    ("S08", "Nashville 12South", "Nashville", "TN", "M04", "2018-06-02"),
    ("S09", "Charlotte South End", "Charlotte", "NC", "M05", "2019-11-09"),
    ("S10", "Birmingham Pepper Place", "Birmingham", "AL", "M06", "2021-05-22"),
]


def store_prefs(city, on):
    """Which store a customer from `city` walks into on date `on`."""
    after = on >= ALP_OPEN
    if city == "Atlanta":
        return [("S01", .55), ("S02", .45)]
    if city == "Decatur":
        return [("S03", .8), ("S01", .2)]
    if city in ("Marietta", "Smyrna"):
        return [("S04", .85), ("S02", .15)]
    if city in NORTH_SUBURBS:
        return [("S05", .85), ("S02", .15)] if after else [("S02", .9), ("S04", .1)]
    return {"Athens": [("S06", 1)], "Chattanooga": [("S07", 1)],
            "Nashville": [("S08", 1)], "Franklin": [("S08", 1)],
            "Charlotte": [("S09", 1)], "Birmingham": [("S10", 1)]}.get(city, [])


def pick(pairs):
    r, acc = rng.random() * sum(w for _, w in pairs), 0.0
    for v, w in pairs:
        acc += w
        if r <= acc:
            return v
    return pairs[-1][0]


def poisson(lam):
    L, k, p = math.exp(-lam), 0, 1.0
    while True:
        p *= rng.random()
        if p <= L:
            return k
        k += 1


def month_iter(start, end):
    y, m = start.year, start.month
    while dt.date(y, m, 1) <= end:
        yield dt.date(y, m, 1)
        y, m = (y + 1, 1) if m == 12 else (y, m + 1)


def month_end(d):
    nxt = dt.date(d.year + (d.month == 12), d.month % 12 + 1, 1)
    return nxt - dt.timedelta(days=1)


SEASON = {1: .7, 2: .72, 3: .85, 4: .95, 5: 1.0, 6: 1.0, 7: .9,
          8: 1.0, 9: 1.1, 10: 1.25, 11: 1.45, 12: 1.6}

FIRST = ["James", "Maria", "Robert", "Aisha", "Michael", "Linda", "David", "Keisha",
         "William", "Elena", "Marcus", "Priya", "Thomas", "Grace", "Andre", "Hannah",
         "Carlos", "Mei", "Daniel", "Olivia", "Jamal", "Sofia", "Kevin", "Tara",
         "Brian", "Nia", "Samuel", "Rachel", "Darius", "Emily", "Luis", "Yuki"]
LAST = ["Johnson", "Williams", "Brown", "Jones", "Garcia", "Miller", "Davis",
        "Rodriguez", "Martinez", "Wilson", "Anderson", "Thomas", "Jackson", "White",
        "Harris", "Martin", "Thompson", "Moore", "Allen", "Young", "King", "Wright",
        "Scott", "Green", "Baker", "Adams", "Nelson", "Hill", "Campbell", "Mitchell"]
BIZ_A = ["Blue Ridge", "Chattahoochee", "Cumberland", "Piedmont", "Lookout",
         "Tallulah", "Amicalola", "Smoky", "Okefenokee", "Cohutta", "Vogel", "Unicoi"]
BIZ_B = ["Outfitters LLC", "Trail Supply Co", "Adventure Co", "Gear Exchange",
         "Paddle & Pack", "Expeditions Inc"]

# ---------------------------------------------------------------- customers
customers = []   # dicts
sim = []         # simulation params per customer


def new_customer(created, city_row=None, acct_type="STANDARD", segment=None):
    cid = f"C{len(customers) + 1:05d}"
    city, state, _mkt, _w = city_row or pick([(c, c[3]) for c in CITIES])
    segment = segment or pick([("Consumer", .81), ("Pro", .15), ("Wholesale", .04)])
    if acct_type == "TEST":
        name = f"QA Test User {len([c for c in customers if c['account_type']=='TEST'])+1:02d}"
    elif segment == "Wholesale":
        name = f"{rng.choice(BIZ_A)} {rng.choice(BIZ_B)}"
    else:
        name = f"{rng.choice(FIRST)} {rng.choice(LAST)}"
    # Stale CRM flag: set at onboarding, almost never updated.
    status = "inactive" if rng.random() < (.2 if created.year < 2022 else .1) else "active"
    customers.append(dict(customer_id=cid, customer_name=name, segment=segment,
                          account_type=acct_type, account_status=status,
                          home_city=city, home_state=state,
                          created_date=created.isoformat()))
    base = {"Consumer": .15, "Pro": .32, "Wholesale": .3}[segment]
    hazard = {"Consumer": .024, "Pro": .012, "Wholesale": .008}[segment]
    sim.append(dict(rate=base * math.exp(rng.gauss(0, .5) - .125), hazard=hazard,
                    alive=True, start=max(created, DATA_START)))
    return cid


# Existing base at data start
for _ in range(6800):
    y = rng.randint(2018, 2023)
    created = dt.date(y, rng.randint(1, 12), rng.randint(1, 28))
    new_customer(created)
    if rng.random() < .35:            # already lapsed before our data begins
        sim[-1]["alive"] = False

# Monthly acquisition
for m in month_iter(DATA_START, AS_OF):
    growth = 1.0 + .04 * ((m - DATA_START).days / 365)
    for _ in range(poisson(105 * growth)):
        new_customer(m + dt.timedelta(days=rng.randint(0, 27)))
    if m >= dt.date(2026, 3, 1):      # new Alpharetta store drives suburban sign-ups
        north = [c for c in CITIES if c[0] in NORTH_SUBURBS]
        for _ in range(poisson(48)):
            new_customer(m + dt.timedelta(days=rng.randint(0, 27)), rng.choice(north),
                         segment=pick([("Consumer", .85), ("Pro", .15)]))

# Internal accounts
for i in range(90):
    new_customer(dt.date(rng.randint(2018, 2025), rng.randint(1, 12), rng.randint(1, 28)),
                 CITIES[rng.randint(0, 6)], acct_type="EMPLOYEE", segment="Consumer")
    sim[-1]["rate"] = .35
    sim[-1]["hazard"] = .005
test_ids = []
for i in range(25):
    test_ids.append(new_customer(dt.date(2023, 6, 1), CITIES[0], acct_type="TEST",
                                 segment="Consumer"))
    sim[-1]["rate"] = 0.0   # test orders are generated separately below

# ---------------------------------------------------------------- orders
orders, returns = [], []


def add_order(cust, s, day, channel, store_id, gross, status=None):
    oid = f"O{len(orders) + 1:06d}"
    seg, acct = cust["segment"], cust["account_type"]
    if acct == "EMPLOYEE":
        disc_rate = .4
    elif seg == "Wholesale":
        disc_rate = rng.choice([.0, .05, .1])
    else:
        promo = .5 if day.month in (10, 11) else .3
        disc_rate = rng.choice([.1, .15, .2, .25]) if rng.random() < promo else 0.0
    discount = round(gross * disc_rate, 2)
    net = gross - discount
    tax = 0.0 if seg == "Wholesale" else round(net * TAX[cust["home_state"]], 2)
    if channel == "WEB":
        ship = 8.95 if net < 99 else 0.0
    elif channel == "WHOLESALE":
        ship = round(net * .02, 2)
    else:
        ship = 0.0
    if status is None:
        status = pick([("COMPLETE", .91), ("CANCELLED", .055), ("RETURNED", .035)])
    orders.append(dict(order_id=oid, order_date=day.isoformat(),
                       customer_id=cust["customer_id"], channel=channel,
                       store_id=store_id or "", order_status=status,
                       gross_amount=round(gross, 2), discount_amount=discount,
                       tax_amount=tax, shipping_amount=ship,
                       total_amount=round(net + tax + ship, 2)))
    if acct == "TEST":
        return
    ret_day = min(day + dt.timedelta(days=rng.randint(4, 30)), AS_OF)
    if status == "RETURNED":
        returns.append(dict(return_id=f"R{len(returns)+1:06d}", order_id=oid,
                            return_date=ret_day.isoformat(),
                            refund_amount=round(net, 2), return_type="FULL"))
    elif status == "COMPLETE" and rng.random() < .07 and ret_day <= AS_OF:
        returns.append(dict(return_id=f"R{len(returns)+1:06d}", order_id=oid,
                            return_date=ret_day.isoformat(),
                            refund_amount=round(net * rng.uniform(.2, .6), 2),
                            return_type="PARTIAL"))


for cust, s in zip(customers, sim):
    if s["rate"] == 0 or not s["alive"]:
        continue
    for m in month_iter(s["start"].replace(day=1), AS_OF):
        if not s["alive"]:
            break
        boost = 1.35 if (cust["home_city"] in NORTH_SUBURBS and m >= dt.date(2026, 4, 1)) else 1.0
        trend = 1.0 + .03 * ((m - DATA_START).days / 365)
        for _ in range(poisson(s["rate"] * SEASON[m.month] * boost * trend)):
            lo = s["start"] if m <= s["start"] <= month_end(m) else m
            hi = min(month_end(m), AS_OF)
            day = lo + dt.timedelta(days=rng.randint(0, max(0, (hi - lo).days)))
            if cust["segment"] == "Wholesale":
                channel, store = "WHOLESALE", None
                gross = math.exp(rng.gauss(math.log(1500), .5))
            else:
                prefs = [p for p in store_prefs(cust["home_city"], day)
                         if p[0] != "S05" or day >= ALP_OPEN]
                in_store = prefs and rng.random() < (.62 if cust["home_city"] in NORTH_SUBURBS
                                                     and day >= ALP_OPEN else .5)
                channel, store = ("STORE", pick(prefs)) if in_store else ("WEB", None)
                mu = math.log(210) if cust["segment"] == "Pro" else math.log(92)
                gross = math.exp(rng.gauss(mu, .6))
            add_order(cust, s, day, channel, store, max(gross, 6.0))
        if rng.random() < s["hazard"]:
            s["alive"] = False

# QA load test, Sep 8–12 2026: big fake web orders from TEST accounts.
# Most were written with status COMPLETE by the test harness.
test_custs = [c for c in customers if c["account_type"] == "TEST"]
for _ in range(60):
    c = rng.choice(test_custs)
    day = dt.date(2026, 9, rng.randint(8, 12))
    add_order(c, None, day, "WEB", None, rng.uniform(2000, 6000),
              status="COMPLETE" if rng.random() < .6 else "TEST")
# Background smoke tests, a few per month
for m in month_iter(DATA_START, AS_OF):
    for _ in range(rng.randint(2, 6)):
        c = rng.choice(test_custs)
        add_order(c, None, m + dt.timedelta(days=rng.randint(0, 27)), "WEB", None,
                  rng.uniform(1, 60), status=rng.choice(["TEST", "COMPLETE"]))

orders.sort(key=lambda o: (o["order_date"], o["order_id"]))

# ---------------------------------------------------------------- dim_date
dim_date = []
d = DATA_START
while d <= dt.date(2027, 1, 31):
    fy = d.year if d.month >= 2 else d.year - 1
    fm = (d.month - 2) % 12 + 1
    fq = (fm - 1) // 3 + 1
    dim_date.append(dict(date_key=d.isoformat(), calendar_year=d.year,
                         calendar_quarter=(d.month - 1) // 3 + 1, calendar_month=d.month,
                         fiscal_year=fy, fiscal_quarter=fq, fiscal_month=fm,
                         fiscal_period=f"FY{fy}-Q{fq}"))
    d += dt.timedelta(days=1)

cities = [dict(city=c, state=s, market_id=m or "") for c, s, m, _ in CITIES]
markets = [dict(market_id=a, market_name=b) for a, b in MARKETS]
stores = [dict(store_id=a, store_name=b, city=c, state=s, market_id=m, opened_date=o)
          for a, b, c, s, m, o in STORES]

TABLES = {
    "orders": orders, "order_returns": returns, "customers": customers, "stores": stores,
    "markets": markets, "cities": cities, "dim_date": dim_date,
}

# ---------------------------------------------------------------- write out
os.makedirs(os.path.join(HERE, "csv"), exist_ok=True)
for name, rows in TABLES.items():
    with open(os.path.join(HERE, "csv", f"{name}.csv"), "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0].keys()))
        w.writeheader()
        w.writerows(rows)

db_path = os.path.join(HERE, "peachtree.db")
if os.path.exists(db_path):
    os.remove(db_path)
con = sqlite3.connect(db_path)
for name, rows in TABLES.items():
    cols = list(rows[0].keys())
    types = ["REAL" if isinstance(rows[0][c], float) else
             "INTEGER" if isinstance(rows[0][c], int) else "TEXT" for c in cols]
    con.execute(f"CREATE TABLE {name} ({', '.join(f'{c} {t}' for c, t in zip(cols, types))})")
    con.executemany(f"INSERT INTO {name} VALUES ({','.join('?' * len(cols))})",
                    [tuple(r[c] for c in cols) for r in rows])
con.commit()
con.close()

# Compact column-oriented bundle for the browser demo
bundle = {"as_of": AS_OF.isoformat(), "tables": {}}
for name, rows in TABLES.items():
    cols = list(rows[0].keys())
    bundle["tables"][name] = {"cols": cols, "rows": [[r[c] for c in cols] for r in rows]}
with open(os.path.join(HERE, "bundle.json"), "w", encoding="utf-8") as f:
    json.dump(bundle, f, separators=(",", ":"))

print({k: len(v) for k, v in TABLES.items()})
