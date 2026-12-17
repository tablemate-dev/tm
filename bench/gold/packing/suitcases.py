"""Packing two suitcases evenly. Plan: the set of (thing, suitcase)."""
import cpmpy as cp

from bench.gold import normal
from bench.meaning import Gold, pairs

NUMBERS = [1, 2, 3, 4, 5]
GOAL = "min"
THINGS = {"Camera": 2, "Boots": 3, "Laptop": 2, "Jacket": 4, "Books": 5, "Shoes": 2, "Toiletries": 1}
CASES = ["Red", "Blue"]


def build():
    x = {(t, c): cp.boolvar(name=f"x_{t}_{c}") for t in THINGS for c in CASES}
    load = {c: cp.sum(w * x[t, c] for t, w in THINGS.items()) for c in CASES}
    requirements = {
        1: [cp.sum(x[t, c] for c in CASES) == 1 for t in THINGS],
        2: [load[c] <= 12 for c in CASES],
        3: [x["Camera", c] == x["Laptop", c] for c in CASES],
        4: [x["Books", c] + x["Jacket", c] <= 1 for c in CASES],
        5: [cp.sum(x[t, "Red"] for t in THINGS) <= 3],
    }
    canon = lambda: frozenset((normal(t), normal(c)) for (t, c), v in x.items() if v.value())
    return Gold(requirements, cp.max(list(load.values())), canon)


def decode(rows):
    return pairs(rows, list(THINGS), CASES, ignore=("weight", "kg"))
