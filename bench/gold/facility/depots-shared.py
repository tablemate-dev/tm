"""Capacitated facility location, two towns sharing a lorry: which depot each town sends to. Plan: the set of (town, site).
Which sites are open follows from it in any good plan, so it is not part of the plan."""
import cpmpy as cp

from bench.gold import normal
from bench.meaning import Gold, pairs

NUMBERS = [1, 2, 3, 4]
GOAL = "min"
SITES = ["Ridge", "Shore", "Vale"]
TOWNS = ["Alton", "Brent", "Corby", "Dunn"]
TONNES = {"Alton": 4, "Brent": 3, "Corby": 5, "Dunn": 2}
OPENING = {"Ridge": 20, "Shore": 15, "Vale": 18}
PER_TONNE = {"Alton": (1, 3, 2), "Brent": (2, 1, 3), "Corby": (3, 2, 1), "Dunn": (2, 2, 1)}


def requirement4(x):
    return [x["Corby", s] == x["Dunn", s] for s in SITES]


def build():
    x = {(t, s): cp.boolvar(name=f"x_{t}_{s}") for t in TOWNS for s in SITES}
    is_open = {s: cp.boolvar(name=f"open_{s}") for s in SITES}
    requirements = {
        1: [cp.sum(x[t, s] for s in SITES) == 1 for t in TOWNS],
        2: [x[t, s] <= is_open[s] for t in TOWNS for s in SITES],
        3: [cp.sum(TONNES[t] * x[t, s] for t in TOWNS) <= 9 for s in SITES],
        4: requirement4(x),
    }
    cost = cp.sum(OPENING[s] * is_open[s] for s in SITES) + cp.sum(
        TONNES[t] * PER_TONNE[t][i] * x[t, s] for t in TOWNS for i, s in enumerate(SITES))
    canon = lambda: frozenset((normal(t), normal(s)) for (t, s), v in x.items() if v.value())
    return Gold(requirements, cost, canon)


def decode(rows):
    return pairs(rows, TOWNS, SITES, ignore=("open", "cost", "tonne", "ton"))
