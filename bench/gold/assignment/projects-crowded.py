"""Assignment of students to projects, one per project at most: no plan. Plan: the set of (student, project)."""
import cpmpy as cp

from bench.gold import normal
from bench.meaning import Gold, pairs

NUMBERS = [1, 2, 3, 4, 5]
GOAL = "max"
STUDENTS = ["Dan", "Eva", "Finn", "Gia", "Hal"]
PROJECTS = ["Robot", "Garden", "Radio"]
RANK = {"Dan": (3, 1, 2), "Eva": (3, 2, 1), "Finn": (2, 3, 1), "Gia": (3, 1, 2), "Hal": (1, 2, 3)}
AT_MOST = 1


def build():
    x = {(s, p): cp.boolvar(name=f"x_{s}_{p}") for s in STUDENTS for p in PROJECTS}
    members = lambda p: cp.sum(x[s, p] for s in STUDENTS)
    requirements = {
        1: [cp.sum(x[s, p] for p in PROJECTS) == 1 for s in STUDENTS],
        2: [members(p) <= AT_MOST for p in PROJECTS],
        3: [members(p) >= 1 for p in PROJECTS],
        4: [x["Dan", p] + x["Eva", p] <= 1 for p in PROJECTS],
        5: [x["Gia", "Garden"] == 0],
    }
    objective = cp.sum(RANK[s][i] * x[s, p] for s in STUDENTS for i, p in enumerate(PROJECTS))
    canon = lambda: frozenset((normal(s), normal(p)) for (s, p), v in x.items() if v.value())
    return Gold(requirements, objective, canon)


def decode(rows):
    return pairs(rows, STUDENTS, PROJECTS, ignore=("rank", "score", "pref", "choice"))
