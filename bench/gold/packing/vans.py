"""Bin packing: which van each box goes in. Plan: the set of (box, van)."""
import cpmpy as cp

from bench.gold import normal
from bench.meaning import Gold, pairs

NUMBERS = [1, 2, 3, 4]
GOAL = "min"
BOXES = {"Books": 18, "Crockery": 12, "Lamp": 5, "Plants": 9, "Tools": 15, "Linen": 7}
VANS = ["Van1", "Van2", "Van3"]


def build():
    x = {(b, v): cp.boolvar(name=f"x_{b}_{v}") for b in BOXES for v in VANS}
    used = {v: cp.boolvar(name=f"used_{v}") for v in VANS}
    definitions = [used[v] == cp.any(x[b, v] for b in BOXES) for v in VANS]
    requirements = {
        1: [cp.sum(x[b, v] for v in VANS) == 1 for b in BOXES],
        2: [cp.sum(w * x[b, v] for b, w in BOXES.items()) <= 35 for v in VANS],
        3: [x["Lamp", v] + x["Plants", v] <= 1 for v in VANS],
        4: [x["Tools", "Van1"] == 1],
    }
    canon = lambda: frozenset((normal(b), normal(v)) for (b, v), var in x.items() if var.value())
    return Gold(requirements, cp.sum(used.values()), canon, definitions)


def decode(rows):
    return pairs(rows, list(BOXES), VANS, ignore=("weight", "kg"))
