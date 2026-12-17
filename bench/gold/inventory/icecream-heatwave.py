"""Production planning with stock, in a heatwave (no plan): how many tubs are made each day. Plan: the five numbers."""
import cpmpy as cp

from bench.gold import normal
from bench.judge import Unjudgeable
from bench.meaning import Gold, values

NUMBERS = [1, 2, 3, 4]
GOAL = "min"
DAYS = ["Mon", "Tue", "Wed", "Thu", "Fri"]
WANT = [4, 6, 3, 12, 5]
COST = [3, 3, 3, 4, 4]
INITIAL = 3


def build():
    make = [cp.intvar(0, 30, name=f"make_{d}") for d in DAYS]
    stock = [INITIAL + cp.sum(make[:k + 1]) - sum(WANT[:k + 1]) for k in range(len(DAYS))]   # at each day's end
    requirements = {
        1: [s >= 0 for s in stock],
        2: [m <= 6 for m in make],
        3: [s <= 5 for s in stock],
        4: [make[2] <= 2],
    }
    canon = lambda: tuple(m.value() for m in make)
    return Gold(requirements, cp.sum(c * m for c, m in zip(COST, make)), canon)


def decode(rows):
    found = values(rows, DAYS, prefer=("make", "made", "produc", "tub", "batch"),
                   ignore=("stock", "kept", "keep", "left", "inv", "store", "freez", "end", "start"))
    if sorted(found) != sorted(normal(d) for d in DAYS):
        raise Unjudgeable("the table must have one row for every day")
    return tuple(found[normal(d)] for d in DAYS)
