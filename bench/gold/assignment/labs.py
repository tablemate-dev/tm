"""Assignment with capacities: which assistant takes which session. Plan: the set of (assistant, session)."""
import cpmpy as cp

from bench.gold import normal
from bench.meaning import Gold, pairs

NUMBERS = [1, 2, 3, 4, 5]
GOAL = "max"
A = ["Ana", "Ben", "Cy"]
S = ["Mon1", "Mon2", "Tue1", "Wed1", "Wed2"]
RATING = {"Ana": (5, 3, 2, 4, 1), "Ben": (2, 4, 5, 3, 3), "Cy": (4, 4, 1, 2, 5)}
SAME_TIME = [("Mon1", "Mon2"), ("Wed1", "Wed2")]


def build():
    x = {(a, s): cp.boolvar(name=f"x_{a}_{s}") for a in A for s in S}
    takes = lambda a: cp.sum(x[a, s] for s in S)
    requirements = {
        1: [cp.sum(x[a, s] for a in A) == 1 for s in S],
        2: [takes(a) <= 2 for a in A],
        3: [x[a, s] + x[a, t] <= 1 for a in A for s, t in SAME_TIME],
        4: [x["Ben", s] == 0 for s in S if s.startswith("Wed")],
        5: [takes("Ana") >= 1, takes("Cy") >= 1],
    }
    objective = cp.sum(RATING[a][i] * x[a, s] for a in A for i, s in enumerate(S))
    canon = lambda: frozenset((normal(a), normal(s)) for (a, s), v in x.items() if v.value())
    return Gold(requirements, objective, canon)


def decode(rows):
    return pairs(rows, A, S, ignore=("rating", "score", "pref", "like"))
