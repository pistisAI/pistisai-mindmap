#!/usr/bin/env python3
"""Invent the demo business's transactions.

Deterministic: same seed, same file, so screenshots do not drift between runs. Every
amount, payee and description here is made up for Northwind Repair; nothing is read
from a real account.

    python3 tool/make_demo_tx.py                 # writes data/transactions.sample.json
    python3 tool/make_demo_tx.py --out /tmp/x.json
"""
import argparse
import json
import random
from datetime import date, timedelta

START = date(2025, 9, 1)
MONTHS = 16  # 2025-09 .. 2026-12

PAYEES_IN = [
    ("counter repair", "counter repair · appliance", "Sales"),
    ("counter repair", "counter repair · small engine", "Sales"),
    ("maintenance retainer", "Mill Street Property — retainer", "Retainers"),
    ("maintenance retainer", "Ashgrove Rentals — retainer", "Retainers"),
    ("parts resale", "parts resale · Kestrel Supply order", "Sales"),
]
PAYEES_OUT = [
    ("Kestrel Supply", "parts order", "Parts"),
    ("Direct Parts Co", "parts order", "Parts"),
    ("Mill Street Holdings", "workshop rent", "Rent"),
    ("Hydro Sherbrooke", "workshop power", "Utilities"),
    ("Gaz Metro", "workshop heat", "Utilities"),
    ("Bell Canada", "shop line and internet", "Utilities"),
    ("Payroll — two technicians", "payroll", "Payroll"),
    ("Rivard Insurance", "liability premium", "Insurance"),
    ("Bench Software", "shop software", "Software"),
    ("Revenu Quebec", "GST/QST remittance", "Tax"),
    ("Desjardins", "account fees", "Fees"),
    ("Petro-Canada", "van fuel", "Fuel"),
    ("Outils Ltee", "hand tools", "Tools"),
]


def month_iter(start, months):
    y, m = start.year, start.month
    for _ in range(months):
        yield y, m
        m += 1
        if m == 13:
            m = 1
            y += 1


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default="data/transactions.sample.json")
    args = ap.parse_args()

    rnd = random.Random(20261208)
    tx = []
    balance = 11400.0

    def add(day, desc, sub, amt, cat):
        nonlocal balance
        balance = round(balance + amt, 2)
        tx.append({
            "d": day.isoformat(),
            "m": f"{day.year}-{day.month:02d}",
            "desc": desc,
            "sub": sub,
            "amt": round(amt, 2),
            "bal": balance,
            "cat": cat,
        })

    for y, m in month_iter(START, MONTHS):
        # the two retainers land at the start of the month
        add(date(y, m, 2), *PAYEES_IN[2][:1], PAYEES_IN[2][1], 1450.0, PAYEES_IN[2][2])
        add(date(y, m, 5), *PAYEES_IN[3][:1], PAYEES_IN[3][1], 1150.0, PAYEES_IN[3][2])
        # counter work through the month: about $7,100 a month, as the record says
        for _ in range(rnd.randint(11, 14)):
            day = date(y, m, rnd.randint(1, 28)) if m != 12 else date(y, m, rnd.randint(1, 27))
            which = rnd.choice([PAYEES_IN[0], PAYEES_IN[1]])
            add(day, which[0], which[1], round(rnd.uniform(320, 900), 2), which[2])
        # parts resale: two orders a month, about $4,500
        for _ in range(2):
            day = date(y, m, rnd.choice([9, 22]))
            add(day, *PAYEES_IN[4][:1], PAYEES_IN[4][1], round(rnd.uniform(1800, 2700), 2), PAYEES_IN[4][2])
        # parts buying: about $2,300 a month
        for _ in range(2):
            day = date(y, m, rnd.choice([7, 21]))
            p = rnd.choice(PAYEES_OUT[:2])
            add(day, p[0], p[1], -round(rnd.uniform(950, 1350), 2), p[2])
        for day_n in (15, 30 if m != 2 else 28):
            add(date(y, m, day_n), PAYEES_OUT[6][0], PAYEES_OUT[6][1], -3200.0, PAYEES_OUT[6][2])
        add(date(y, m, 1), PAYEES_OUT[2][0], PAYEES_OUT[2][1], -2150.0, PAYEES_OUT[2][2])
        for p, lo, hi in ((PAYEES_OUT[3], 160, 200), (PAYEES_OUT[4], 60, 100), (PAYEES_OUT[5], 45, 58)):
            add(date(y, m, 12), p[0], p[1], -round(rnd.uniform(lo, hi), 2), p[2])
        add(date(y, m, 18), PAYEES_OUT[7][0], PAYEES_OUT[7][1], -180.0, PAYEES_OUT[7][2])
        add(date(y, m, 3), PAYEES_OUT[8][0], PAYEES_OUT[8][1], -95.0, PAYEES_OUT[8][2])
        add(date(y, m, 27), PAYEES_OUT[10][0], PAYEES_OUT[10][1], -12.95, PAYEES_OUT[10][2])
        for _ in range(3):
            add(date(y, m, rnd.randint(1, 28)), PAYEES_OUT[11][0], PAYEES_OUT[11][1],
                -round(rnd.uniform(48, 72), 2), PAYEES_OUT[11][2])
        # the owner draws a modest amount; without it the account just fills up
        add(date(y, m, 25), "Owner draw", "transfer to personal", -1900.0, "Owner")
        if m in (1, 4, 7, 10):
            add(date(y, m, 20), PAYEES_OUT[9][0], PAYEES_OUT[9][1], -round(rnd.uniform(520, 900), 2), PAYEES_OUT[9][2])
            add(date(y, m, 9), PAYEES_OUT[12][0], PAYEES_OUT[12][1], -round(rnd.uniform(90, 340), 2), PAYEES_OUT[12][2])

    tx.sort(key=lambda r: (r["d"], r["desc"]))
    # balances must follow the sorted order, not the generation order
    running = 11400.0
    for row in tx:
        running = round(running + row["amt"], 2)
        row["bal"] = running

    payload = {
        "first": tx[0]["d"],
        "last": tx[-1]["d"],
        "count": len(tx),
        "tx": tx,
    }
    with open(args.out, "w", encoding="utf-8") as fh:
        json.dump(payload, fh, indent=1)
    print(f"wrote {args.out} · {len(tx)} transactions · {payload['first']} → {payload['last']}")


if __name__ == "__main__":
    main()
