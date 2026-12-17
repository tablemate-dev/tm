"""A small tour: the order of the stops. Plan: the shops in the order they are visited."""
import cpmpy as cp

from bench.meaning import Gold, route, route_canon

NUMBERS = [1, 2, 3, 4]
GOAL = "min"
DEPOT = "Depot"
SHOPS = ["Butcher", "Florist", "Grocer", "Chemist", "Tailor"]
KM = {("Depot", "Butcher"): 4, ("Depot", "Florist"): 3, ("Depot", "Grocer"): 6, ("Depot", "Chemist"): 7,
      ("Depot", "Tailor"): 5, ("Butcher", "Florist"): 2, ("Butcher", "Grocer"): 5, ("Butcher", "Chemist"): 6,
      ("Butcher", "Tailor"): 4, ("Florist", "Grocer"): 4, ("Florist", "Chemist"): 5, ("Florist", "Tailor"): 6,
      ("Grocer", "Chemist"): 2, ("Grocer", "Tailor"): 3, ("Chemist", "Tailor"): 4}


def km(a, b):
    return KM.get((a, b), KM.get((b, a)))


def build():
    n = len(SHOPS)
    pos = {s: cp.intvar(1, n, name=f"pos_{s}") for s in SHOPS}
    # the length: from the depot to the first stop, between stops one place apart, back from the last
    legs = [km(DEPOT, s) * (pos[s] == 1) + km(s, DEPOT) * (pos[s] == n) for s in SHOPS]
    legs += [km(a, b) * ((pos[a] + 1 == pos[b]) | (pos[b] + 1 == pos[a]))
             for i, a in enumerate(SHOPS) for b in SHOPS[i + 1:]]
    requirements = {
        1: [cp.AllDifferent(list(pos.values()))],
        2: [],                                  # by the shape of the plan
        3: [pos["Butcher"] < pos["Chemist"]],
        4: [pos["Florist"] <= 2],
    }
    canon = lambda: route_canon(pos)
    # every position in the model, even with requirements left out
    definitions = [v >= 1 for v in pos.values()]
    return Gold(requirements, cp.sum(legs), canon, definitions)


def decode(rows):
    return route(rows, DEPOT, SHOPS)
