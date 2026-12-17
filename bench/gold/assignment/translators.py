"""Assignment: which translator takes which document. Plan: the set of (translator, document)."""
import cpmpy as cp

from bench.gold import normal
from bench.meaning import Gold, pairs

NUMBERS = [1, 2, 3, 4]
GOAL = "min"
T = ["Iris", "Jon", "Kemal", "Lea"]
D = ["Contract", "Manual", "Leaflet"]
HOURS = {"Iris": (6, 8, 5), "Jon": (4, 6, 7), "Kemal": (7, 5, 6), "Lea": (5, 7, 4)}


def build():
    x = {(t, d): cp.boolvar(name=f"x_{t}_{d}") for t in T for d in D}
    takes = lambda t: cp.sum(x[t, d] for d in D)
    requirements = {
        1: [cp.sum(x[t, d] for t in T) == 1 for d in D],
        2: [takes(t) <= 1 for t in T],
        3: [x["Jon", "Contract"] == 0],
        4: [takes("Iris") + takes("Lea") <= 1],
    }
    objective = cp.sum(HOURS[t][i] * x[t, d] for t in T for i, d in enumerate(D))
    canon = lambda: frozenset((normal(t), normal(d)) for (t, d), v in x.items() if v.value())
    return Gold(requirements, objective, canon)


def decode(rows):
    return pairs(rows, T, D, ignore=("hour", "cost"))
