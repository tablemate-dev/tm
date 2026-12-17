"""A small job shop: when each step starts. Plan: the start hour of each (order, machine)."""
import cpmpy as cp

from bench.gold import normal
from bench.meaning import Gold, steps

NUMBERS = [1, 2, 3, 4]
GOAL = "min"
ROUTES = {"A": [("Saw", 3), ("Lathe", 2)], "B": [("Lathe", 2), ("Saw", 1)], "C": [("Saw", 2), ("Lathe", 3)]}
MACHINES = ["Saw", "Lathe"]
HORIZON = 20


def build():
    start = {(o, m): cp.intvar(0, HORIZON, name=f"start_{o}_{m}") for o, r in ROUTES.items() for m, _ in r}
    hours = {(o, m): h for o, r in ROUTES.items() for m, h in r}
    end = lambda k: start[k] + hours[k]
    requirements = {
        1: [start[o, r[1][0]] >= end((o, r[0][0])) for o, r in ROUTES.items()],
        2: [(end(a) <= start[b]) | (end(b) <= start[a])
            for m in MACHINES for a in start for b in start if a < b and a[1] == m and b[1] == m],
        3: [end(k) <= 10 for k in start],
        4: [start["C", m] >= 2 for m, _ in ROUTES["C"]],
    }
    canon = lambda: tuple(sorted(((normal(o), normal(m)), v.value()) for (o, m), v in start.items()))
    return Gold(requirements, cp.max([end(k) for k in start]), canon)


def decode(rows):
    return steps(rows, ROUTES)
