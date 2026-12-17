"""Production planning with stock: how many cakes are baked each day. Plan: the four numbers."""
import cpmpy as cp

from bench.gold import normal
from bench.judge import Unjudgeable
from bench.meaning import Gold, inventory_values

NUMBERS = [1, 2, 3, 4, 5]
GOAL = "min"
DAYS = ["Day1", "Day2", "Day3", "Day4"]
WANT = [3, 4, 3, 2]
COST = [2, 3, 2, 1]


def build():
    bake = [cp.intvar(0, 20, name=f"bake_{d}") for d in DAYS]
    stock = [cp.sum(bake[:k + 1]) - sum(WANT[:k + 1]) for k in range(len(DAYS))]   # at the end of each day
    requirements = {
        1: [s >= 0 for s in stock],
        2: [b <= 6 for b in bake],
        3: [s <= 4 for s in stock[:-1]],
        4: [bake[2] == 0],
        5: [stock[-1] == 0],
    }
    canon = lambda: tuple(b.value() for b in bake)
    return Gold(requirements, cp.sum(c * b for c, b in zip(COST, bake)), canon)


def decode(rows):
    found = inventory_values(rows, DAYS, prefer=("bake", "make", "produc", "cake", "batch"),
                   ignore=("stock", "kept", "keep", "left", "inv", "store"))
    if sorted(found) != sorted(normal(d) for d in DAYS):
        raise Unjudgeable("the table must have one row for every day")
    return tuple(found[normal(d)] for d in DAYS)
