"""A three-machine job shop, the Shirts washed first: when each step starts. Plan: the start hour of each (load, machine)."""
import cpmpy as cp

from bench.gold import normal
from bench.meaning import Gold, steps

NUMBERS = [1, 2, 3, 4, 5]
GOAL = "min"
ROUTES = {"Sheets": [("Washer", 2), ("Dryer", 2)], "Towels": [("Washer", 1), ("Dryer", 2)],
          "Shirts": [("Washer", 1), ("Dryer", 1), ("Iron", 2)]}
HORIZON = 20


def requirement4(start, end):
    return [start[j, "Washer"] >= end(("Shirts", "Washer")) for j in ROUTES if j != "Shirts"]


def build():
    start = {(j, m): cp.intvar(0, HORIZON, name=f"start_{j}_{m}") for j, r in ROUTES.items() for m, _ in r}
    hours = {(j, m): h for j, r in ROUTES.items() for m, h in r}
    end = lambda k: start[k] + hours[k]
    requirements = {
        1: [start[j, b[0]] >= end((j, a[0])) for j, r in ROUTES.items() for a, b in zip(r, r[1:])],
        2: [(end(a) <= start[b]) | (end(b) <= start[a]) for a in start for b in start if a < b and a[1] == b[1]],
        3: [end(k) <= 9 for k in start],
        4: requirement4(start, end),
        5: [end(("Sheets", "Dryer")) <= 6],
    }
    canon = lambda: tuple(sorted(((normal(j), normal(m)), v.value()) for (j, m), v in start.items()))
    return Gold(requirements, cp.max([end(k) for k in start]), canon)


def decode(rows):
    return steps(rows, ROUTES)
