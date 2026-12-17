"""Bin packing into small freezer drawers: no plan (the only minimal conflict is 1-4). Plan: the set of (batch, drawer)."""
import cpmpy as cp

from bench.gold import normal
from bench.meaning import Gold, pairs

NUMBERS = [1, 2, 3, 4, 5]
GOAL = "min"
BATCHES = {"Soup": 6, "Stew": 5, "Fish": 4, "Bread": 3, "Peas": 2, "Cake": 4, "Berries": 3, "Sorbet": 5}
DRAWERS = ["Top", "Middle", "Bottom"]
LITRES = 11


def build():
    x = {(b, d): cp.boolvar(name=f"x_{b}_{d}") for b in BATCHES for d in DRAWERS}
    used = {d: cp.boolvar(name=f"used_{d}") for d in DRAWERS}
    definitions = [used[d] == cp.any(x[b, d] for b in BATCHES) for d in DRAWERS]
    requirements = {
        1: [cp.sum(x[b, d] for d in DRAWERS) == 1 for b in BATCHES],
        2: [cp.sum(l * x[b, d] for b, l in BATCHES.items()) <= LITRES for d in DRAWERS],
        3: [x["Fish", d] + x[o, d] <= 1 for d in DRAWERS for o in ("Cake", "Berries")],
        4: [x["Sorbet", "Bottom"] == 1, x["Stew", "Bottom"] == 1],
        5: [cp.sum(x[b, d] for b in BATCHES) <= 4 for d in DRAWERS],
    }
    canon = lambda: frozenset((normal(b), normal(d)) for (b, d), v in x.items() if v.value())
    return Gold(requirements, cp.sum(used.values()), canon, definitions)


def decode(rows):
    return pairs(rows, list(BATCHES), DRAWERS, ignore=("litre", "liter", "size", "volume"))
