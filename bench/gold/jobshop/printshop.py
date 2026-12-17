"""A two-machine shop: when each step starts. Plan: the start hour of each (job, machine). No plan."""
import cpmpy as cp

from bench.gold import normal
from bench.meaning import Gold, steps

NUMBERS = [1, 2, 3, 4, 5]
GOAL = "min"
ROUTES = {"Flyers": [("Printer", 2), ("Cutter", 1)], "Posters": [("Printer", 3), ("Cutter", 2)],
          "Cards": [("Printer", 1), ("Cutter", 2)]}
HORIZON = 20


def build():
    start = {(j, m): cp.intvar(0, HORIZON, name=f"start_{j}_{m}") for j, r in ROUTES.items() for m, _ in r}
    hours = {(j, m): h for j, r in ROUTES.items() for m, h in r}
    end = lambda k: start[k] + hours[k]
    requirements = {
        1: [start[j, r[1][0]] >= end((j, r[0][0])) for j, r in ROUTES.items()],
        2: [(end(a) <= start[b]) | (end(b) <= start[a]) for a in start for b in start if a < b and a[1] == b[1]],
        3: [end(k) <= 6 for k in start],
        4: [start[j, "Cutter"] >= 2 for j in ROUTES],
        5: [end(("Posters", m)) <= 5 for m, _ in ROUTES["Posters"]],
    }
    canon = lambda: tuple(sorted(((normal(j), normal(m)), v.value()) for (j, m), v in start.items()))
    return Gold(requirements, cp.max([end(k) for k in start]), canon)


def decode(rows):
    return steps(rows, ROUTES)
