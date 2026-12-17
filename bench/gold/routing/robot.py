"""A tour of four rooms. Plan: the rooms in the order they are visited. No plan: 3, 4 and 5 conflict."""
import cpmpy as cp

from bench.meaning import Gold, route, route_canon

NUMBERS = [1, 2, 3, 4, 5]
GOAL = "min"
DOCK = "Dock"
ROOMS = ["Lab", "Library", "Office", "Studio"]
M = {("Dock", "Lab"): 30, ("Dock", "Library"): 20, ("Dock", "Office"): 40, ("Dock", "Studio"): 25,
     ("Lab", "Library"): 15, ("Lab", "Office"): 20, ("Lab", "Studio"): 35, ("Library", "Office"): 30,
     ("Library", "Studio"): 10, ("Office", "Studio"): 25}


def dist(a, b):
    return M.get((a, b), M.get((b, a)))


def build():
    n = len(ROOMS)
    pos = {r: cp.intvar(1, n, name=f"pos_{r}") for r in ROOMS}
    legs = [dist(DOCK, r) * (pos[r] == 1) + dist(r, DOCK) * (pos[r] == n) for r in ROOMS]
    legs += [dist(a, b) * ((pos[a] + 1 == pos[b]) | (pos[b] + 1 == pos[a]))
             for i, a in enumerate(ROOMS) for b in ROOMS[i + 1:]]
    requirements = {
        1: [cp.AllDifferent(list(pos.values()))],
        2: [],                                  # by the shape of the plan
        3: [pos["Lab"] < pos["Office"]],
        4: [pos["Office"] <= 2],
        5: [pos["Lab"] == pos["Library"] + 1],
    }
    canon = lambda: route_canon(pos)
    # every position in the model, even with requirements left out
    definitions = [v >= 1 for v in pos.values()]
    return Gold(requirements, cp.sum(legs), canon, definitions)


def decode(rows):
    return route(rows, DOCK, ROOMS)
