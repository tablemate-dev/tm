"""Judging a tablemate model against the gold engine.

    python -m bench.judge MODEL.tm...         each model against its problem's gold encoding
    python -m bench.judge --references        every reference model in ../models
    python -m bench.judge --solver minizinc ...    answered by HiGHS through MiniZinc, not CLP(FD)
    python -m bench.judge bench/minizinc/*/*.mzn   models written in MiniZinc, by their optimal value

The model is exported by export.pl (rows, CLP(FD)'s residual goals per numbered constraint, the
objective, and the model's own answer), its rows are mapped onto the gold engine's variables by
the names the text uses, and its constraints are translated into CPMpy. Then:

    answer_ok         the model's answer is right: a plan that meets every gold requirement and
                      reaches the gold optimum, or "no plan" with a conflict minimal in gold
    model_ok          the whole model admits exactly the gold plans (on the requirements gold
                      can meet together, when there is no plan), and has an objective exactly
                      when the request has a goal
    requirements_ok   how many numbered constraints admit exactly the plans of their gold
                      requirement, on the table's domains

Auxiliary variables (sums, counts, maxima) are defined by the chosen values; their definitions
are kept as hard constraints and only the rest of a constraint is negated when looking for a
plan that one side admits and the other does not.
"""
import argparse
import json
import re
import shutil
import subprocess
import sys
from functools import reduce
from itertools import count
from operator import mul
from pathlib import Path

import cpmpy as cp

from . import gold as G

ROOT = Path(__file__).resolve().parent.parent
EXPORT = Path(__file__).resolve().parent / "export.pl"
MODELS = ROOT / "models"
NAMES = ROOT / "bench" / "gold" / "names.json"
MINIZINC = ROOT / "src" / "answer_minizinc.mjs"
MZN_MODELS = ROOT / "bench" / "minizinc"
MZN_SOLVE = MZN_MODELS / "solve.mjs"
SOLVERS = ("clpfd", "minizinc")
SECONDS = 60        # for the answer, whatever the solver (export.pl has its own 60)
BIG = 10_000


class Unjudgeable(Exception):
    """The model can't be compared with gold (its table doesn't keep the text's names, or it
    uses a CLP(FD) constraint the judge does not translate)."""


# --- exporting --------------------------------------------------------------------------

def missing(solver):
    """What the solver needs and isn't there, or None."""
    if solver == "minizinc":
        if not shutil.which("node"):
            return "the minizinc solver needs Node.js"
        if not (ROOT / "web" / "node_modules" / "minizinc" / "dist" / "minizinc.wasm").exists():
            return "the minizinc solver needs its package: run npm install --prefix web (or make deps)"
    return None


def export(path, timeout=300, solver="clpfd"):
    """The model as export.pl gives it, its answer found by CLP(FD) or by HiGHS through MiniZinc.
    Of a model written in MiniZinc (.mzn), the sense of its objective and its answer only."""
    if Path(path).suffix == ".mzn":
        return _json_of(["node", str(MZN_SOLVE), "--seconds", str(SECONDS), str(path)], timeout)
    if solver == "clpfd":
        return _json_of(["swipl", str(EXPORT), "--", str(path)], timeout)
    exported = _json_of(["swipl", str(EXPORT), "--", str(path), "no-answer"], timeout)
    if exported.get("status") != "ok":
        return exported
    solved = _json_of(["node", str(MINIZINC), "--json", "--seconds", str(SECONDS), str(path)], timeout)
    if solved.get("status") == "ok":
        return {**exported, "answer": solved["answer"]}
    if "MiniZinc" in solved["error"]:       # the solver's failure, not the model's: nothing to send back
        return {**exported, "answer": {"status": "failed", "error": solved["error"]}}
    return {"status": "error", "error": solved["error"]}


def _json_of(command, timeout):
    try:
        out = subprocess.run(command, capture_output=True, text=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        return {"status": "error", "error": f"the model took more than {timeout} s to translate and solve"}
    try:
        return json.loads(out.stdout.strip().splitlines()[-1])
    except (IndexError, json.JSONDecodeError):
        return {"status": "error", "error": (out.stderr or out.stdout).strip()[-800:]}


def problem_of(path):
    """The problem a reference model encodes: models/rostering/ward.tm is rostering/ward."""
    path = Path(path)
    pid = path.stem.replace("_", "-")
    return G.load(path.parent.name, "library" if pid == "library-desk" else pid)


def together(blocks):
    """Constraints as one: the goals of all, or false if any can't hold. Each has auxiliary variables of
    its own, a0, a1, ..., so those of the second get names of their own, and so on."""
    def renamed(t, k):
        if isinstance(t, list):
            return [renamed(x, k) for x in t]
        if isinstance(t, dict):
            return {key: f"{x}_{k}" if key == "v" and x.startswith("a") else renamed(x, k) for key, x in t.items()}
        return t
    if len(blocks) == 1:
        return blocks[0]
    if any(b["goals"] is False for b in blocks):
        return {"goals": False}
    return {"goals": [g for k, b in enumerate(blocks) for g in (renamed(b["goals"], k) if k else b["goals"])]}


def resolve_requirements(problem, exported):
    """The constraints of a reference by the number of their requirement, as bench/gold/names.json gives
    them: for each problem, the name of the CONSTRAINT of each requirement in order, a list of names for one
    said in several, or null for one that the tables make hold. (A collection's problem has no numbered requirements: its names are free.)"""
    if exported.get("status") != "ok" or isinstance(problem, G.AnswerProblem):
        return exported
    listed = json.loads(NAMES.read_text()).get(f"{problem.domain}/{problem.id}", [])
    numbers = {name: n for n, names in enumerate(listed, 1) if names for name in ([names] if isinstance(names, str) else names)}
    unknown = [name for name in exported["constraints"] if name not in numbers]
    if unknown:
        return {"status": "error", "error": f"{', '.join(unknown)}: not a name of {problem.domain}/{problem.id} in bench/gold/names.json"}
    answer = exported["answer"].copy()
    if answer.get("status") == "unsat":
        answer["conflict"] = sorted({numbers[name] for name in answer["conflict"]})
    blocks = {}
    for name, block in exported["constraints"].items():
        blocks.setdefault(str(numbers[name]), []).append(block)
    return {**exported, "constraints": {n: together(bs) for n, bs in blocks.items()},
            "held": [n for n, name in enumerate(listed, 1) if name is None], "answer": answer}


# --- rows onto gold variables ---------------------------------------------------------------

def row_map(problem, rows):
    """{row value id: gold decision name}, by the names in each row's given columns."""
    if problem.domain == "scheduling":
        entities = {"task": {G.normal(t): t for t in problem.raw["tasks"]}}
    else:
        entities = {"person": {G.normal(p): p.lower() for p in problem.raw["people"]},
                    "shift": {G.normal(s): s.lower() for s in problem.raw["shifts"]}}
    mapping = {}
    for row in rows:
        given = [c for c in row if not isinstance(c, (dict, list))]     # a list doesn't name the row
        chosen = [c["v"] for c in row if isinstance(c, dict)]
        if len(chosen) != 1:
            raise Unjudgeable("each row must have exactly one chosen value to compare it with gold")
        found = {}
        for kind, names in entities.items():
            hits = {names[G.normal(g)] for g in given if G.normal(g) in names}
            if len(hits) != 1:
                raise Unjudgeable(f"the row {given} must name exactly one {kind} of the text")
            found[kind] = hits.pop()
        key = found["task"] if problem.domain == "scheduling" else (found["person"], found["shift"])
        if key in mapping.values():
            raise Unjudgeable(f"two rows are for {key}")
        mapping[chosen[0]] = key
    names, _ = G.Gold(problem).variables()
    if set(mapping.values()) != set(names):
        raise Unjudgeable("the table must have one row for every decision of the request")
    return mapping


# --- residual goals into CPMpy ----------------------------------------------------------------

class Block:
    """The constraints of one export block (the table, a numbered constraint, the objective):
    definitions of auxiliary variables, and restrictions."""

    _ids = count()

    def __init__(self, goals, rowvars, extra=None):
        self._id = next(self._ids)
        self.rowvars = rowvars
        self.aux = {}
        self.defs, self.restrictions = [], []
        self.false = goals is False
        if self.false:
            return
        defined = self._definitions(goals)
        for g, used in zip(goals, defined):
            if not used:
                self.restrictions.append(self.boolean(g))
        undefined = set(self.aux) - self._defined
        if undefined:
            raise Unjudgeable(f"auxiliary variables without a definition: {sorted(undefined)}")
        self.extra = self.integer(extra) if extra is not None else None

    # definitions: aux #= Expr, Expr #<==> aux, global_cardinality's counts
    def _definitions(self, goals):
        self._defined = set()
        used = []
        for g in goals:
            used.append(self._definition(g))
        return used

    def _definition(self, g):
        f, a = g.get("f"), g.get("a", [])
        if f in ("#=", "#<==>"):
            for left, right in ((a[0], a[1]), (a[1], a[0])):
                if self._is_new_aux(left) and left["v"] not in _vars(right):
                    self._defined.add(left["v"])
                    v = self.var(left)
                    self.defs.append(v == (self.integer(right) if f == "#=" else self.boolean(right)))
                    return True
            # a linear equation that introduces an auxiliary, once (E + 12 #= D + C + B + A)
            if f == "#=":
                once = [n for n, k in _occurrences(g).items()
                        if k == 1 and n.startswith("a") and n not in self._defined]
                if once:
                    self._defined.add(once[0])
                    self.defs.append(self.integer(a[0]) == self.integer(a[1]))
                    return True
            return False
        if f == "element" and (self._is_new_aux(a[0]) or self._is_new_aux(a[2])):
            # element(I, List, V): V is the I-th of List (from 1). It defines V, or I when the
            # list's values are distinct (a row found through a chosen value).
            for t in (a[0], a[2]):
                if self._is_new_aux(t):
                    self._defined.add(t["v"])
            self.defs.append(self._index_in_range(a[0], a[1]) & (self._element(a[0], a[1]) == self.integer(a[2])))
            return True
        if f == "tuples_in":
            # tuples_in([[I, K1, ...]], Tuples): a row found through chosen values; defines I
            for t in a[0]["list"][0]["list"]:
                if self._is_new_aux(t):
                    self._defined.add(t["v"])
            self.defs.append(self._tuples(a[0], a[1]))
            return True
        if f == "global_cardinality":
            values = [self.integer(x) for x in a[0]["list"]]
            leftover = False
            for pair in a[1]["list"]:
                value, count = pair["a"]
                expr = cp.Count(values, value)
                if self._is_new_aux(count):
                    self._defined.add(count["v"])
                    self.defs.append(self.var(count) == expr)
                else:
                    self.restrictions.append(expr == self.integer(count))
                    leftover = True
            return True
        return False

    def _element(self, index, items):
        return cp.cpm_array([self.integer(x) for x in items["list"]])[self.integer(index) - 1]

    def _tuples(self, variables, tuples):
        return cp.all([cp.Table([self.integer(x) for x in vs["list"]], [[int(x) for x in t["list"]] for t in tuples["list"]])
                       for vs in variables["list"]])

    def _index_in_range(self, index, items):
        i = self.integer(index)
        return (i >= 1) & (i <= len(items["list"]))

    def _is_new_aux(self, t):
        return isinstance(t, dict) and "v" in t and t["v"].startswith("a") and t["v"] not in self._defined

    def var(self, t):
        name = t["v"]
        if name.startswith("r"):
            return self.rowvars[name]
        if name not in self.aux:
            self.aux[name] = cp.intvar(-BIG, BIG, name=f"aux_{self._id}_{name}")
        return self.aux[name]

    def integer(self, t):
        if isinstance(t, int):
            return t
        if "v" in t:
            return self.var(t)
        if "f" not in t:
            raise Unjudgeable(f"unexpected term {t}")
        f, a = t["f"], t["a"]
        if f in _COMPARISONS or f in _LOGIC or f == "in":
            return self.boolean(t)
        x = [self.integer(y) for y in a]
        if f == "+":
            return x[0] + x[1]
        if f == "-":
            return -x[0] if len(x) == 1 else x[0] - x[1]
        if f == "*":
            return x[0] * x[1]
        if f == "^" and isinstance(x[1], int) and x[1] > 0:         # CLP(FD) writes X * X as X^2
            return reduce(mul, [x[0]] * x[1])
        if f == "mod":                      # from 0 to the divisor - 1, whichever way the solver rounds
            return (x[0] % x[1] + x[1]) % x[1]
        if f == "div":                      # rounded down: what is divided is a multiple, so no solver rounds it
            return (x[0] - (x[0] % x[1] + x[1]) % x[1]) // x[1]
        if f == "abs":
            return cp.abs(x[0])
        if f == "max":
            return cp.max(x)
        if f == "min":
            return cp.min(x)
        raise Unjudgeable(f"the judge does not translate {f}/{len(a)}")

    def boolean(self, t):
        if isinstance(t, int) or "v" in t:
            return self.integer(t) == 1
        f, a = t["f"], t["a"]
        if f in _COMPARISONS:
            return _COMPARISONS[f](self.integer(a[0]), self.integer(a[1]))
        if f == "#\\" and len(a) == 1:
            return ~self.boolean(a[0])
        if f in _LOGIC:
            x, y = self.boolean(a[0]), self.boolean(a[1])
            return _LOGIC[f](x, y)
        if f == "in":
            return _in_domain(self.integer(a[0]), a[1])
        if f == "tuples_in":
            return self._tuples(a[0], a[1])
        if f == "element":
            return self._index_in_range(a[0], a[1]) & (self._element(a[0], a[1]) == self.integer(a[2]))
        if f in ("all_distinct", "all_different"):
            return cp.AllDifferent([self.integer(y) for y in a[0]["list"]])
        if f == "global_cardinality":
            values = [self.integer(y) for y in a[0]["list"]]
            return cp.all([cp.Count(values, p["a"][0]) == self.integer(p["a"][1]) for p in a[1]["list"]])
        raise Unjudgeable(f"the judge does not translate {f}/{len(a)}")

    def holds(self):
        """The block as one boolean, given its definitions."""
        if self.false:
            return cp.BoolVal(False)
        return cp.all(self.restrictions) if self.restrictions else cp.BoolVal(True)


_COMPARISONS = {"#=": lambda x, y: x == y, "#\\=": lambda x, y: x != y, "#<": lambda x, y: x < y,
                "#>": lambda x, y: x > y, "#=<": lambda x, y: x <= y, "#>=": lambda x, y: x >= y}
_LOGIC = {"#<==>": lambda x, y: x == y, "#==>": lambda x, y: (~x) | y, "#<==": lambda x, y: x | (~y),
          "#\\/": lambda x, y: x | y, "#/\\": lambda x, y: x & y, "#\\": lambda x, y: x != y}


def _occurrences(t, counts=None):
    counts = {} if counts is None else counts
    if isinstance(t, dict):
        if "v" in t:
            counts[t["v"]] = counts.get(t["v"], 0) + 1
        for x in t.get("a", []) + t.get("list", []):
            _occurrences(x, counts)
    return counts


def _vars(t):
    if isinstance(t, dict):
        if "v" in t:
            return {t["v"]}
        return set().union(*(_vars(x) for x in t.get("a", []) + t.get("list", [])))
    return set()


def _intervals(d):
    if isinstance(d, int):
        return [(d, d)]
    f, a = d["f"], d["a"]
    if f == "..":
        low, high = (None if isinstance(x, dict) else x for x in a)
        return [(low, high)]
    if f == "\\/":
        return _intervals(a[0]) + _intervals(a[1])
    raise Unjudgeable(f"unexpected domain {d}")


def _in_domain(x, d):
    parts = []
    for low, high in _intervals(d):
        conds = ([x >= low] if low is not None else []) + ([x <= high] if high is not None else [])
        parts.append(cp.all(conds) if conds else cp.BoolVal(True))
    return cp.any(parts)


# --- comparisons ---------------------------------------------------------------------------

def _sat(constraints):
    return bool(cp.Model([c for c in constraints if c is not True]).solve(solver="ortools"))


def same_plans(hard, gold_constraints, blocks):
    """Whether, under the hard constraints, the gold constraints and the blocks admit the same plans."""
    defs = [d for b in blocks for d in b.defs]
    mine = cp.all([b.holds() for b in blocks]) if blocks else cp.BoolVal(True)
    theirs = cp.all(gold_constraints) if gold_constraints else cp.BoolVal(True)
    return not _sat(hard + defs + [theirs, ~mine]) and not _sat(hard + defs + [mine, ~theirs])


def judge_answer(problem, exported):
    """A collection's problem: right when the model finds a plan with the gold's optimal value. Its
    plan can't be checked (gold has the value only), nor its requirements (they aren't numbered)."""
    score = {"usable": exported.get("status") == "ok", "answer_ok": False, "model_ok": None,
             "requirements_ok": 0, "requirements": 0, "requirements_wrong": [], "plan_ok": None,
             "optimal": None, "conflict_ok": None, "conflict": None, "objective_ok": None,
             "unjudgeable": None, "numbers": None}
    if not score["usable"]:
        score["error"] = exported.get("error")
        return score
    objective = exported.get("objective")
    score["objective_ok"] = objective is not None and objective.get("sense") == problem.goal["sense"]
    answer = exported["answer"]
    if answer.get("status") == "sat":
        value = answer.get("objective")
        score["optimal"] = value is not None and value == problem.objective
        score["answer_ok"] = bool(score["optimal"] and score["objective_ok"])
    elif answer.get("status") == "unsat":
        score["conflict"] = answer.get("conflict")
    return score


def judge(problem, exported, facts=None, plan_only=False):
    """The scores of an exported model; facts are the gold facts (cached across trials). plan_only:
    its plan and answer only, whatever its names (the benchmark's runs); otherwise also
    requirement by requirement, by the names in gold/names.json."""
    answer = exported.get("answer") or {}
    if answer.get("status") == "failed":        # the solver itself failed: no answer to judge
        score = judge(problem, {**exported, "answer": {"status": "timeout"}}, facts, plan_only)
        return {**score, "unjudgeable": answer["error"]}
    if isinstance(problem, G.AnswerProblem):
        return judge_answer(problem, exported)
    if exported.get("status") == "ok" and "rows" not in exported:
        raise ValueError(f"{problem.id}: a model in MiniZinc can be judged only by an optimal value, on a collection's problem")
    if not plan_only:
        exported = resolve_requirements(problem, exported)
    if isinstance(problem, G.PyProblem):
        from . import meaning
        return meaning.judge(problem, exported, plan_only)
    g = G.Gold(problem)
    facts = facts or gold_facts(problem)
    score = {"usable": exported.get("status") == "ok", "answer_ok": False, "model_ok": None if plan_only else False,
             "requirements_ok": 0, "requirements": 0 if plan_only else len(problem.numbers), "plan_ok": None,
             "optimal": None, "conflict_ok": None, "conflict": None, "objective_ok": None,
             "unjudgeable": None, "numbers": None}
    if not score["usable"]:
        score["error"] = exported.get("error")
        return score
    if not plan_only:
        numbers = sorted([int(n) for n in exported["constraints"]] + exported["held"])
        if numbers != problem.numbers:
            score["numbers"] = f"the model has constraints {numbers}, the request requirements {problem.numbers}"
    score["objective_ok"] = (exported["objective"] is None) == (problem.goal is None)
    answer = exported["answer"]
    try:
        mapping = row_map(problem, exported["rows"])
    except Unjudgeable as e:
        score["unjudgeable"] = str(e)
        return score
    # the answer
    if answer["status"] == "sat":
        ids = [c["v"] for row in exported["rows"] for c in row if isinstance(c, dict)]
        values = {mapping[i]: v for i, v in zip(sorted(ids, key=lambda s: int(s[1:])), answer["values"])}
        ok, value = g.check_values(values)
        score["plan_ok"] = ok
        if ok and problem.goal:
            score["optimal"] = value == facts["optimum"]
        score["answer_ok"] = ok and score["optimal"] is not False
    elif answer["status"] == "unsat":
        score["conflict"] = answer["conflict"]
        score["answer_ok"] = not facts["has_plan"]
        if not facts["has_plan"] and not plan_only:     # with free names, the conflict can't be mapped
            score["conflict_ok"] = g.is_minimal_conflict(answer["conflict"])
    if plan_only:
        return score
    # the model
    try:
        names, structure = g.variables()
        rowvars = {i: names[key] for i, key in mapping.items()}
        table = Block(exported["table"]["goals"], rowvars)
        hard = table.defs + [table.holds()]
        blocks = {int(n): Block(b["goals"], rowvars) for n, b in exported["constraints"].items()}
        wrong = [n for n in problem.numbers
                 if not same_plans(hard, g.constraints(structure, [n]), [blocks[n]] if n in blocks else [])]
        score["requirements_wrong"] = wrong
        score["requirements_ok"] = len(problem.numbers) - len(wrong)
        probe = facts["probe"]
        whole = same_plans([], g.constraints(structure, probe),
                           [table] + [blocks[n] for n in probe if n in blocks])
        score["model_ok"] = whole and score["objective_ok"]
    except Unjudgeable as e:
        score["unjudgeable"] = str(e)
    return score


_FACTS = {}


def gold_facts(problem):
    if isinstance(problem, (G.PyProblem, G.AnswerProblem)):
        return None
    key = (problem.domain, problem.id)
    if key not in _FACTS:
        g = G.Gold(problem)
        has_plan = g.feasible(problem.numbers)
        _FACTS[key] = {"has_plan": has_plan, "optimum": g.optimum() if has_plan else None,
                       "probe": g.relaxed()}
    return _FACTS[key]


def ok(score):
    if score["requirements"] == 0:          # a collection's problem: judged by its answer
        return bool(score["answer_ok"]) and not score["unjudgeable"]
    return (score["answer_ok"] and score["model_ok"] and score["requirements_ok"] == score["requirements"]
            and not score["numbers"] and not score["unjudgeable"])


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("models", nargs="*", type=Path, metavar="MODEL.tm")
    ap.add_argument("--references", action="store_true", help="every reference model")
    ap.add_argument("--solver", choices=SOLVERS, default="clpfd")
    args = ap.parse_args(argv)
    paths = sorted(MODELS.glob("*/*.tm")) if args.references else args.models
    if not paths:
        print(__doc__)
        return 2
    lacking = missing("minizinc" if any(p.suffix == ".mzn" for p in paths) else args.solver)
    if lacking:
        ap.error(lacking)
    bad = 0
    for path in paths:
        try:
            problem = problem_of(path)
        except FileNotFoundError:
            print(f"{path}: no gold problem (skipped)")
            continue
        exported = export(path, solver=args.solver)
        score = judge(problem, exported)
        bad += not ok(score)
        summary = {k: score[k] for k in ("answer_ok", "model_ok", "requirements_ok", "requirements")}
        problems = {k: score[k] for k in ("error", "numbers", "unjudgeable") if score.get(k)}
        if (exported.get("answer") or {}).get("status") == "timeout":
            problems["answer"] = "none in time"
        print(f"{'ok ' if ok(score) else 'BAD'} {problem.domain}/{problem.id}: {summary} {problems or ''}")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
