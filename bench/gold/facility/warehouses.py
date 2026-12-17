"""Facility location: which warehouse supplies each store. Plan: the set of (store, site).
Which sites are open follows from it in any good plan, so it is not part of the plan."""
import cpmpy as cp

from bench.gold import normal
from bench.meaning import Gold, pairs

NUMBERS = [1, 2, 3, 4]
GOAL = "min"
SITES = ["Avon", "Bury", "Cobb"]
STORES = ["North", "South", "East", "West"]
OPENING = {"Avon": 10, "Bury": 8, "Cobb": 12}
SUPPLY = {"North": (2, 5, 4), "South": (6, 3, 5), "East": (4, 6, 2), "West": (5, 4, 3)}


def build():
    x = {(st, si): cp.boolvar(name=f"x_{st}_{si}") for st in STORES for si in SITES}
    is_open = {si: cp.boolvar(name=f"open_{si}") for si in SITES}
    requirements = {
        1: [cp.sum(x[st, si] for si in SITES) == 1 for st in STORES],
        2: [x[st, si] <= is_open[si] for st in STORES for si in SITES],
        3: [cp.sum(x[st, si] for st in STORES) <= 3 for si in SITES],
        4: [is_open["Avon"] + is_open["Cobb"] <= 1],
    }
    cost = cp.sum(OPENING[si] * is_open[si] for si in SITES) + cp.sum(
        SUPPLY[st][i] * x[st, si] for st in STORES for i, si in enumerate(SITES))
    canon = lambda: frozenset((normal(st), normal(si)) for (st, si), v in x.items() if v.value())
    return Gold(requirements, cost, canon)


def decode(rows):
    return pairs(rows, STORES, SITES, ignore=("open", "cost"))
