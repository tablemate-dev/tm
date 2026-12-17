"""The gold engine: each problem's own encoding, solved with CPMpy and OR-Tools.

Copied from experiment-2 (bench/problems.py and bench/gold.py), so that tablemate does not
depend on the earlier experiments. It is independent of tablemate: it decides what a correct
answer is, and its variables are what a model's rows are mapped onto to judge the model.

    scheduling   one integer per task, 1..number of tasks (the "step": day, sprint, slot...)
    rostering    one boolean per person and shift, true if the person works the shift

The problems of the other domains have their gold as a Python module (bench/gold/<domain>/<id>.py),
judged by meaning (bench/meaning.py), and their text in problems/<domain>/<id>.txt.
"""
import json
import re
from dataclasses import dataclass
from itertools import combinations
from pathlib import Path

import cpmpy as cp

GOLD = Path(__file__).resolve().parent / "gold"
TEXTS = Path(__file__).resolve().parent.parent / "problems"
EXAMPLES = {"scheduling": "chores", "rostering": "library"}


def normal(name):
    """A name for matching: lowercase letters and digits only (TutorialA, tutorial_a -> tutoriala)."""
    return re.sub(r"[^a-z0-9]", "", str(name).lower())


@dataclass(frozen=True)
class Problem:
    id: str
    domain: str
    raw: dict

    @property
    def requirements(self):
        return self.raw["requirements"]

    @property
    def numbers(self):
        return list(range(1, len(self.requirements) + 1))

    @property
    def goal(self):
        return self.raw.get("goal")

    def text(self):
        lines = [self.raw["intro"], ""]
        lines += [f"{n}. {r['text']}" for n, r in enumerate(self.requirements, 1)]
        if self.goal:
            lines += ["", f"Goal: {self.goal['text']}"]
        return "\n".join(lines)


@dataclass(frozen=True)
class PyProblem:
    """A problem whose gold is a Python module, judged by meaning."""
    id: str
    domain: str

    @property
    def module(self):
        from . import meaning
        return meaning.module(self.domain, self.id)

    def text(self):
        return (TEXTS / self.domain / f"{self.id}.txt").read_text().strip()

    @property
    def numbers(self):
        return [int(m) for m in re.findall(r"^(\d+)\.", self.text(), re.M)]

    @property
    def goal(self):
        m = re.search(r"^Goal: (.*)$", self.text(), re.M)
        return {"text": m.group(1)} if m else None


@dataclass(frozen=True)
class AnswerProblem:
    """A problem from a collection (bench/collect.py): its text verbatim, unnumbered, and as gold
    only its optimal value; judged by the answer alone."""
    id: str
    domain: str
    raw: dict

    def text(self):
        return (TEXTS / self.domain / f"{self.id}.txt").read_text().strip()

    @property
    def numbers(self):
        return []

    @property
    def goal(self):
        return {"text": None, "sense": self.raw["sense"]}

    @property
    def objective(self):
        return self.raw["objective"]


def load(domain, pid):
    if (GOLD / domain / f"{pid}.py").exists():
        return PyProblem(pid, domain)
    raw = json.loads((GOLD / domain / f"{pid}.json").read_text())
    if "objective" in raw and "requirements" not in raw:
        return AnswerProblem(pid, domain, raw)
    return Problem(pid, domain, raw)


def load_all(domain, ids=None):
    """The problems of a domain: those in ids, or else all but the worked example."""
    pids = sorted({path.stem for path in (GOLD / domain).glob("*.json")} |
                  {path.stem for path in (GOLD / domain).glob("*.py")})
    pids = [p for p in pids if p in ids] if ids else [p for p in pids if p != EXAMPLES.get(domain)]
    return [load(domain, pid) for pid in pids]


class Gold:
    def __init__(self, problem):
        self.p = problem

    def variables(self):
        """(decision name -> variable, structure for the gold constraints)."""
        p = self.p
        if p.domain == "scheduling":
            n = len(p.raw["tasks"])
            s = {t: cp.intvar(1, n, name=t) for t in p.raw["tasks"]}
            return {t: v for t, v in s.items()}, s
        x = {pp.lower(): {sh.lower(): cp.boolvar(name=f"{pp}_{sh}") for sh in p.raw["shifts"]}
             for pp in p.raw["people"]}
        names = {(pp.lower(), sh.lower()): x[pp.lower()][sh.lower()]
                 for pp in p.raw["people"] for sh in p.raw["shifts"]}
        return names, x

    def constraints(self, structure, active):
        p = self.p
        if p.domain == "scheduling":
            return [c for n in active for g in p.requirements[n - 1]["gold"]
                    for c in _schedule(g, structure, p.raw["tasks"])]
        people = [q.lower() for q in p.raw["people"]]
        return [c for n in active for g in p.requirements[n - 1]["gold"]
                for c in _roster(g["form"], g["args"], structure, people)]

    def objective(self, structure):
        """("min" | "max", expression), or None."""
        g = self.p.goal
        if not g:
            return None
        if self.p.domain == "scheduling":
            sense, task = g["gold"]
            return ("min" if sense == "earliest" else "max"), structure[task]
        gg = g["gold"]
        if gg["form"] == "balance":
            return "min", cp.max([cp.sum(list(row.values())) for row in structure.values()])
        return "min", cp.sum(list(structure[gg["args"]["P"]].values()))

    def model(self, active, objective):
        names, st = self.variables()
        m = cp.Model(self.constraints(st, active), [v >= v.lb for v in names.values()])
        if objective and (obj := self.objective(st)):
            (m.minimize if obj[0] == "min" else m.maximize)(obj[1])
        return m, names, st

    def feasible(self, active):
        return bool(self.model(active, False)[0].solve(solver="ortools"))

    def optimum(self):
        m, _, st = self.model(self.p.numbers, True)
        if not m.solve(solver="ortools"):
            return None
        obj = self.objective(st)
        return None if obj is None else int(obj[1].value())

    def check_values(self, values):
        """Whether a plan ({decision name: value}) meets every gold requirement, and its goal value."""
        m, names, st = self.model(self.p.numbers, False)
        if set(values) != set(names):
            return False, None
        m += [names[n] == values[n] for n in names]
        if not m.solve(solver="ortools"):
            return False, None
        obj = self.objective(st)
        return True, None if obj is None else int(obj[1].value())

    def is_minimal_conflict(self, numbers):
        numbers = sorted(set(numbers or []))
        if not numbers or not set(numbers) <= set(self.p.numbers) or self.feasible(numbers):
            return False
        return all(self.feasible([m for m in numbers if m != n]) for n in numbers)

    def relaxed(self):
        """The requirements to compare models on: all of them if there is a plan; otherwise all but a
        smallest set whose removal leaves a plan."""
        if self.feasible(self.p.numbers):
            return self.p.numbers
        for size in range(1, len(self.p.numbers) + 1):
            for drop in combinations(self.p.numbers, size):
                rest = [n for n in self.p.numbers if n not in drop]
                if self.feasible(rest):
                    return rest
        return []


def _schedule(c, s, tasks):
    kind, *args = c
    if kind == "horizon":
        return [s[t] <= args[0] for t in tasks]
    if kind == "capacity":
        return [cp.Count([s[t] for t in tasks], d) <= args[0] for d in range(1, len(tasks) + 1)]
    if kind == "precedes":
        return [s[args[0]] < s[args[1]]]
    if kind == "needs":
        return [s[a] < s[args[0]] for a in args[1]]
    if kind == "same_step":
        return [s[args[0]] == s[args[1]]]
    if kind == "apart":
        return [s[args[0]] != s[args[1]]]
    if kind == "at":
        return [s[args[0]] == args[1]]
    if kind == "by":
        return [s[args[0]] <= args[1]]
    raise ValueError(kind)


def _roster(form, a, x, people):
    if form == "S needs N of G":
        return [cp.sum([x[p][s] for p in a["G"]]) >= a["N"] for s in a["S"]]
    if form == "S needs exactly N":
        return [cp.sum([x[p][s] for p in people]) == a["N"] for s in a["S"]]
    if form == "S needs N":
        return [cp.sum([x[p][s] for p in people]) >= a["N"] for s in a["S"]]
    if form == "S has_at_most N":
        return [cp.sum([x[p][s] for p in people]) <= a["N"] for s in a["S"]]
    if form == "P works S":
        return [x[p][s] == 1 for p in a["P"] for s in a["S"]]
    if form == "P off S":
        return [x[p][s] == 0 for p in a["P"] for s in a["S"]]
    if form == "P only_works S":
        return [x[p][s] == 0 for p in a["P"] for s in x[p] if s not in a["S"]]
    if form == "P works_at_most N":
        return [cp.sum(list(x[p].values())) <= a["N"] for p in a["P"]]
    if form == "P works_at_least N":
        return [cp.sum(list(x[p].values())) >= a["N"] for p in a["P"]]
    if form == "P with Q":
        return [x[a["P"]][s] == x[a["Q"]][s] for s in x[a["P"]]]
    if form == "P apart Q":
        return [x[a["P"]][s] + x[a["Q"]][s] <= 1 for s in x[a["P"]]]
    if form == "at_most_one_of S":
        return [cp.sum([x[p][s] for s in a["S"]]) <= 1 for p in people]
    if form == "no_two_in_a_row S":
        return [x[p][s] + x[p][t] <= 1 for p in people for s, t in zip(a["S"], a["S"][1:])]
    raise ValueError(form)
