"""An open walk past five sights, from the Hotel to the Station, the Park last. Plan: the sights in the order they are seen."""
import cpmpy as cp

from bench.meaning import Gold, route, route_canon

NUMBERS = [1, 2, 3, 4, 5]
GOAL = "min"
START, END = "Hotel", "Station"
SIGHTS = ["Castle", "Bridge", "Museum", "Market", "Park"]
MIN = {("Hotel", "Castle"): 10, ("Hotel", "Bridge"): 6, ("Hotel", "Museum"): 8, ("Hotel", "Market"): 12,
       ("Hotel", "Park"): 9, ("Castle", "Bridge"): 5, ("Castle", "Museum"): 7, ("Castle", "Market"): 9,
       ("Castle", "Park"): 11, ("Bridge", "Museum"): 4, ("Bridge", "Market"): 8, ("Bridge", "Park"): 6,
       ("Museum", "Market"): 5, ("Museum", "Park"): 7, ("Market", "Park"): 4, ("Castle", "Station"): 14,
       ("Bridge", "Station"): 10, ("Museum", "Station"): 9, ("Market", "Station"): 6, ("Park", "Station"): 5}


def walk(a, b):
    return MIN.get((a, b), MIN.get((b, a)))


def requirement4(pos, n):
    return [pos["Park"] == n]


def build():
    n = len(SIGHTS)
    pos = {s: cp.intvar(1, n, name=f"pos_{s}") for s in SIGHTS}
    legs = [walk(START, s) * (pos[s] == 1) + walk(s, END) * (pos[s] == n) for s in SIGHTS]
    legs += [walk(a, b) * ((pos[a] + 1 == pos[b]) | (pos[b] + 1 == pos[a]))
             for i, a in enumerate(SIGHTS) for b in SIGHTS[i + 1:]]
    requirements = {
        1: [cp.AllDifferent(list(pos.values()))],
        2: [],                                  # by the shape of the plan
        3: [pos["Museum"] < pos["Market"]],
        4: requirement4(pos, n),
        5: [pos["Castle"] == pos["Bridge"] + 1],
    }
    canon = lambda: route_canon(pos)
    # every position in the model, even with requirements left out
    definitions = [v >= 1 for v in pos.values()]
    return Gold(requirements, cp.sum(legs), canon, definitions)


def decode(rows):
    return route(rows, START, SIGHTS, END)
