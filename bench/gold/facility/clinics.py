"""Facility location without opening costs: which clinic serves each village. Plan: the set of
(village, town). No plan: every clinic is needed to keep travel within 20 minutes."""
import cpmpy as cp

from bench.gold import normal
from bench.meaning import Gold, pairs

NUMBERS = [1, 2, 3, 4]
GOAL = "min"
TOWNS = ["Ash", "Elm", "Oak"]
VILLAGES = ["Dale", "Ford", "Holt", "Kirk", "Moor"]
MINUTES = {"Dale": (10, 25, 30), "Ford": (25, 10, 25), "Holt": (30, 15, 10), "Kirk": (15, 20, 35), "Moor": (35, 30, 15)}


def build():
    x = {(v, t): cp.boolvar(name=f"x_{v}_{t}") for v in VILLAGES for t in TOWNS}
    is_open = {t: cp.boolvar(name=f"open_{t}") for t in TOWNS}
    requirements = {
        1: [cp.sum(x[v, t] for t in TOWNS) == 1 for v in VILLAGES],
        2: [x[v, t] <= is_open[t] for v in VILLAGES for t in TOWNS],
        3: [cp.sum(is_open.values()) <= 2],
        4: [x[v, t] == 0 for v in VILLAGES for i, t in enumerate(TOWNS) if MINUTES[v][i] > 20],
    }
    travel = cp.sum(MINUTES[v][i] * x[v, t] for v in VILLAGES for i, t in enumerate(TOWNS))
    canon = lambda: frozenset((normal(v), normal(t)) for (v, t), b in x.items() if b.value())
    return Gold(requirements, travel, canon)


def decode(rows):
    return pairs(rows, VILLAGES, TOWNS, ignore=("open", "minute", "time", "travel"))
