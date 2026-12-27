"""The meaning judge: a model against its gold by the plans they allow, whatever the table.

A problem's gold is a Python module, bench/gold/<domain>/<id>.py, written with CPMpy and
independent of tablemate. It has:

    NUMBERS            the requirements' numbers
    GOAL               "min", "max" or None
    build()            a Gold: the constraints of each requirement, the objective, and canon(),
                       the canonical form of the plan the solver found (a hashable value)
    decode(rows)       the same canonical form, read from a tablemate model's plan: rows is a list
                       of Row, with the given values and the chosen values of each row

Plans are compared in canonical form: the sets of plans that the model and gold allow, their
optimal plans, and the plan the model answers with. Problems are small, so plans are enumerated.
Which requirements are wrong is found by leaving each out in turn: when the model and gold agree
without requirement n, n is the one that differs.
"""

import importlib.util
import re
import sys
from dataclasses import dataclass, field
from pathlib import Path

import cpmpy as cp

from . import gold as G
from .judge import BIG, Block, Unjudgeable

LIMIT = 20000          # plans enumerated per set, at most


# --- what a gold module provides ---------------------------------------------------------------

@dataclass
class Gold:
    requirements: dict                  # number -> list of CPMpy constraints
    objective: object = None            # CPMpy expression, or None
    canon: object = None                # () -> canonical plan, from the variables' values
    definitions: list = field(default_factory=list)   # constraints that define helper variables

    def constraints(self, numbers):
        return self.definitions + [c for n in numbers for c in self.requirements[n]]


def module(domain, pid):
    path = G.GOLD / domain / f"{pid}.py"
    spec = importlib.util.spec_from_file_location(f"gold_{domain}_{pid.replace('-', '_')}", path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


# --- rows of a tablemate plan, and decoding helpers ------------------------------------------

@dataclass
class Row:
    given: list         # given values: names normalized (lowercase alphanumerics), numbers as ints
    cells: list         # (column name or None, value) for each chosen value
    table: str = None   # the row's table, when the model has several
    fields: dict = field(default_factory=dict)  # named given columns

    def names(self, entities):
        """The entities of a list that the row names (normalized)."""
        wanted = {G.normal(e) for e in entities}
        return [g for g in self.given if isinstance(g, str) and g in wanted]

    def one(self, entities):
        found = set(self.names(entities))
        if len(found) > 1:
            raise Unjudgeable(f"the row {self.given} names several of {entities}")
        return found.pop() if found else None

    def value(self, ignore=(), prefer=()):
        """The row's one chosen value: if it has several, the one whose column's name contains a
        word of prefer, or else the only one whose name contains no word of ignore."""
        cells = self.cells
        if len(cells) > 1 and prefer:
            cells = [c for c in self.cells if c[0] and any(w in G.normal(c[0]) for w in prefer)] or cells
        if len(cells) > 1 and ignore:
            cells = [c for c in cells if not (c[0] and any(w in G.normal(c[0]) for w in ignore))]
        if len(cells) != 1:
            raise Unjudgeable(f"can't tell which chosen column of the row {self.given} is the decision")
        return cells[0][1]


def pairs(rows, A, B, ignore=(), prefer=()):
    """A set of (a, b) pairs, from rows naming a and b with a 0/1 value, or rows naming a (or b)
    with the other chosen by name, or by number (B's or A's position in the text, from 1)."""
    out = set()
    for row in main_rows(rows, A):
        a, b = row.one(A), row.one(B)
        v = row.value(ignore, prefer)
        if isinstance(v, str):
            if a and not b and v in {G.normal(x) for x in B}:
                out.add((a, v))
            elif b and not a and v in {G.normal(x) for x in A}:
                out.add((v, b))
            else:
                raise Unjudgeable(f"the row {row.given} has the name {v}, which is not one of the other side's")
            continue
        if a and b:
            if v not in (0, 1):
                raise Unjudgeable(f"the row for {a} and {b} has {v}, not 0 or 1")
            if v == 1:
                out.add((a, b))
        elif a and not b:       # a number outside 1..len(B) (often 0) is none of them
            if 1 <= v <= len(B):
                out.add((a, G.normal(B[v - 1])))
        elif b and not a:
            if 1 <= v <= len(A):
                out.add((G.normal(A[v - 1]), b))
        else:
            raise Unjudgeable(f"the row {row.given} names neither one of {A} nor one of {B}")
    return frozenset(out)


def values(rows, A, ignore=(), prefer=()):
    """{a: value}, from rows naming one a each."""
    out = {}
    for row in main_rows(rows, A):
        a = row.one(A)
        if a is None:
            raise Unjudgeable(f"the row {row.given} names none of {A}")
        if a in out:
            raise Unjudgeable(f"two rows are for {a}")
        out[a] = row.value(ignore, prefer)
    return out


def inventory_values(rows, entities, prefer, ignore):
    """Decode a decision table indexed by the request's named or numbered periods."""
    candidates = {r.table for r in rows if any(
        name and any(word in G.normal(name) for word in prefer) for name, _ in r.cells
    )}
    if len(candidates) > 1:
        raise Unjudgeable("several tables could contain the inventory decisions")
    selected = [r for r in rows if r.table in candidates] if candidates else main_rows(rows, entities)
    prefix = re.sub(r"\d+$", "", G.normal(entities[0]))
    out = {}
    for row in selected:
        entity = row.one(entities)
        if entity is None:
            indices = [value for name, value in row.fields.items()
                       if G.normal(name) == prefix and isinstance(value, int)]
            if len(indices) != 1 or not 1 <= indices[0] <= len(entities):
                raise Unjudgeable(f"the row {row.given} names no valid {prefix}")
            entity = G.normal(entities[indices[0] - 1])
        if entity in out:
            raise Unjudgeable(f"two rows are for {entity}")
        out[entity] = row.value(ignore, prefer)
    return out


def route_canon(pos):
    """The canonical form of a route from gold's position variables (stop -> 1..n), as route()
    decodes it: the stops in order, or ("not a route", ...) if two stops share a position."""
    position = {G.normal(s): v.value() for s, v in pos.items()}
    if len(set(position.values())) != len(position):
        return ("not a route", frozenset(position.items()))
    return tuple(sorted(position, key=position.get))


def steps(rows, routes):
    """The start of each step, ((job, machine), start) sorted, from rows naming a job and a machine
    (or a job and the step's number in its route), each with its start. routes: job -> [(machine, hours)]."""
    machines = sorted({m for r in routes.values() for m, _ in r})
    out = {}
    for r in main_rows(rows, list(routes)):
        j, m = r.one(list(routes)), r.one(machines)
        if j is None:
            raise Unjudgeable(f"the row {r.given} names no job")
        route_ = next(v for k, v in routes.items() if G.normal(k) == j)
        if m is None:
            numbers = [g for g in r.given if isinstance(g, int) and 1 <= g <= len(route_)]
            if len(numbers) != 1:
                raise Unjudgeable(f"the row {r.given} names no machine")
            m = G.normal(route_[numbers[0] - 1][0])
        if (j, m) in out:
            raise Unjudgeable(f"two rows are for {j} on the {m}")
        out[j, m] = r.value(prefer=("start", "begin"), ignore=("end", "finish", "dur", "hour"))
    if len(out) != sum(len(r) for r in routes.values()):
        raise Unjudgeable("the table must have one row for every step of every job")
    return tuple(sorted(out.items()))


def route(rows, start, stops, end=None):
    """The stops in the order they are visited, on a route from start to end (back to start if
    end is None): from rows naming two places, 1 if the route goes from the first to the second,
    or from rows naming one place each, with its position. A plan that is not a route decodes to
    ("not a route", ...), which no gold plan equals."""
    end = end or start
    stops = [G.normal(s) for s in stops]
    start, end = G.normal(start), G.normal(end)
    nodes = stops + [start] + ([end] if end != start else [])
    slots = by_slot(rows, nodes, start, end, stops)
    if slots is not None:
        return slots
    rows = main_rows(rows, stops)
    two = [r for r in rows if len(set(r.names(nodes))) == 2]
    one = [r for r in rows if len(set(r.names(nodes))) == 1 and r.cells]
    if two and one:
        rows, two = one, []                         # positions, with the legs derived from them
    if two and len(two) == len(rows):
        succ = {}
        for r in rows:
            a, b = [g for g in r.given if isinstance(g, str) and g in nodes][:2]
            if r.value(ignore=("km", "dist", "min", "time", "metre", "meter")) == 1:
                succ.setdefault(a, []).append(b)
        arcs = ("not a route", frozenset((a, b) for a, bs in succ.items() for b in bs))
        order, here = [], start
        for _ in range(len(stops)):
            nxt = succ.get(here, [])
            if len(nxt) != 1 or nxt[0] not in stops or nxt[0] in order:
                return arcs
            here = nxt[0]
            order.append(here)
        if succ.get(here) != [end] or sum(map(len, succ.values())) != len(stops) + 1:
            return arcs
        return tuple(order)
    position = {}
    for r in rows:
        s = r.one(nodes)
        if s is None:
            raise Unjudgeable(f"the row {r.given} names no place")
        if s in stops:
            position[s] = r.value(ignore=("km", "dist", "min", "time", "metre", "meter"),
                                  prefer=("pos", "order", "stop", "step", "seq", "visit"))
    if sorted(position) != sorted(stops):
        raise Unjudgeable("the table must have one row for every stop")
    if len(set(position.values())) != len(stops):
        return ("not a route", frozenset(position.items()))
    return tuple(sorted(stops, key=lambda s: position[s]))


def by_slot(rows, nodes, start, end, stops):
    """A route from rows per position (a given number) with the place chosen by name: the places
    in the order of the positions, with the start and end at either end or left out. None if the
    plan has no such rows."""
    chosen = [r for r in rows if r.cells]
    if not chosen or any(r.names(nodes) for r in chosen):
        return None
    slots = []
    for r in chosen:
        numbers = [g for g in r.given if isinstance(g, int)]
        places = [v for _, v in r.cells if isinstance(v, str) and v in nodes]
        if len(numbers) != 1 or len(places) != 1:
            return None
        slots.append((numbers[0], places[0]))
    order = [p for _, p in sorted(slots)]
    if order and order[0] == start:
        order = order[1:]
    if order and order[-1] == end:
        order = order[:-1]
    if sorted(order) != sorted(stops):
        return ("not a route", tuple(p for _, p in sorted(slots)))
    return tuple(order)


def rows_of(exported, values_by_id):
    columns = exported.get("columns")
    all_names = names = exported.get("names") or {}
    tables = exported.get("tables")
    shown = exported.get("answer_tables")
    out = []
    for row in exported["rows"]:
        given, cells, table, fields = [], [], None, {}
        if tables:                          # several tables: the row starts with its table's name
            table, row = row[0], row[1:]
            columns = tables[table]
            names = all_names.get(table) or {}      # each table's own
            if shown and table not in shown:
                continue                    # with an ANSWER, only the tables it names
        for i, cell in enumerate(row):
            name = columns[i] if columns and i < len(columns) else None
            if isinstance(cell, dict):
                value = values_by_id[cell["v"]]
                if name in names and isinstance(value, int) and 1 <= value <= len(names[name]):
                    value = G.normal(str(names[name][value - 1]))     # a chosen name, by its number
                cells.append((name, value))
            elif not isinstance(cell, list):        # a list doesn't name the row
                value = cell if isinstance(cell, int) else G.normal(str(cell))
                given.append(value)
                if name:
                    fields[name] = value
        out.append(Row(given, cells, table, fields))
    return out


def main_rows(rows, entities):
    """With several tables, the rows of the tables that name some of the entities (the things the
    plan is about: the boxes, the stores); the other tables (vans, sites) hold derived choices."""
    if len({r.table for r in rows}) <= 1:
        return rows
    keep = {r.table for r in rows if r.names(entities)}
    return [r for r in rows if r.table in keep]


# --- enumeration -------------------------------------------------------------------------------

class TooMany(Exception):
    pass


def plans(constraints, canon):
    """The set of canonical plans meeting the constraints."""
    found = set()
    model = cp.Model([c for c in constraints if c is not True])
    count = model.solveAll(solver="ortools", display=lambda: found.add(canon()), solution_limit=LIMIT)
    if count >= LIMIT:
        raise TooMany()
    return found


def sat(constraints):
    return bool(cp.Model([c for c in constraints if c is not True]).solve(solver="ortools"))


def best(constraints, objective, sense):
    model = cp.Model([c for c in constraints if c is not True])
    if not isinstance(objective, cp.expressions.core.Expression):     # a constant objective
        return objective if model.solve(solver="ortools") else None
    (model.minimize if sense == "min" else model.maximize)(objective)
    return objective.value() if model.solve(solver="ortools") else None


# --- the model's side --------------------------------------------------------------------------

class Model:
    def __init__(self, exported, decode):
        ids = [c["v"] for row in exported["rows"] for c in row if isinstance(c, dict)]
        self.vars = {i: cp.intvar(-BIG, BIG, name=i) for i in ids}
        self.exported, self.decode = exported, decode
        table = Block(exported["table"]["goals"], self.vars)
        self.table = table.defs + [table.holds()]
        self.blocks = {}
        for n, b in exported["constraints"].items():
            block = Block(b["goals"], self.vars)
            self.blocks[int(n) if str(n).isdecimal() else n] = block.defs + [block.holds()]
        self.objective, self.sense, self.objective_defs = None, None, []
        if exported.get("objective"):
            o = exported["objective"]
            block = Block(o["goals"]["goals"] if isinstance(o["goals"], dict) else o["goals"],
                          self.vars, o["expression"])
            self.objective, self.sense = block.extra, "min" if o["sense"] in ("min", "minimize") else "max"
            self.objective_defs = block.defs + [block.holds()]

    def constraints(self, numbers):
        return self.table + [c for n in numbers if n in self.blocks for c in self.blocks[n]]

    def canon(self):
        return self.decode(rows_of(self.exported, {i: v.value() for i, v in self.vars.items()}))

    def canon_of(self, values):
        ids = sorted(self.vars, key=lambda s: int(s[1:]))
        return self.decode(rows_of(self.exported, dict(zip(ids, values))))


# --- the judge -----------------------------------------------------------------------------------

def judge(problem, exported, plan_only=False):
    """The scores of an exported model. plan_only: its plan and answer only, whatever its names
    (the benchmark's runs); otherwise also requirement by requirement, by number."""
    mod = problem.module
    numbers = list(mod.NUMBERS)
    score = {"usable": exported.get("status") == "ok", "answer_ok": False, "model_ok": None if plan_only else False,
             "requirements_ok": 0, "requirements": 0 if plan_only else len(numbers), "requirements_wrong": None,
             "plan_ok": None, "optimal": None, "conflict_ok": None, "conflict": None,
             "objective_ok": None, "unjudgeable": None, "numbers": None}
    if not score["usable"]:
        score["error"] = exported.get("error")
        return score
    if not plan_only:
        have = sorted([int(n) for n in exported["constraints"]] + exported["held"])
        if have != numbers:
            score["numbers"] = f"the model has constraints {have}, the request requirements {numbers}"
    score["objective_ok"] = (exported.get("objective") is not None) == (mod.GOAL is not None)
    try:
        gold, model = mod.build(), Model(exported, mod.decode)
        has_plan = sat(gold.constraints(numbers))
        answer = exported["answer"]
        # the answer
        if answer["status"] == "sat":
            mine = model.canon_of(answer["values"])
            if has_plan:
                every = plans(gold.constraints(numbers), gold.canon)
                score["plan_ok"] = mine in every
                if mod.GOAL:
                    opt = best(gold.constraints(numbers), gold.objective, mod.GOAL)
                    optimal = plans(gold.constraints(numbers) + [gold.objective == opt], gold.canon)
                    score["optimal"] = mine in optimal
            score["answer_ok"] = bool(score["plan_ok"]) and score["optimal"] is not False
        elif answer["status"] == "unsat":
            score["conflict"] = answer["conflict"]
            if plan_only:
                score["answer_ok"] = not has_plan       # its names aren't gold's numbers: no conflict check
            elif not has_plan:
                c, held = answer["conflict"], exported["held"]      # the tables' requirements always hold, and are never named
                score["conflict_ok"] = bool(c) and not sat(gold.constraints(held + c)) and all(
                    sat(gold.constraints(held + [m for m in c if m != n])) for n in c)
                score["answer_ok"] = score["conflict_ok"]
        if plan_only:
            return score
        # the model: the same plans, the same best plans
        same = _same(gold, model, numbers)
        if same and mod.GOAL and has_plan and score["objective_ok"]:
            same = _same_best(gold, model, numbers, mod.GOAL)
        score["model_ok"] = bool(same) and score["objective_ok"]
        # which requirements differ
        if same:
            wrong = []
        else:
            wrong = [n for n in numbers if _same(gold, model, [m for m in numbers if m != n])]
            wrong = wrong or numbers
        score["requirements_wrong"] = wrong
        score["requirements_ok"] = len(numbers) - len(wrong)
    except Unjudgeable as e:
        score["unjudgeable"] = str(e)
    return score


def _same(gold, model, numbers):
    """Whether the model allows the same plans as gold under these requirements (None if there
    are too many to enumerate)."""
    try:
        return plans(gold.constraints(numbers), gold.canon) == plans(model.constraints(numbers), model.canon)
    except TooMany:
        return None


def _same_best(gold, model, numbers, sense):
    if model.objective is None:
        return False
    g = gold.constraints(numbers)
    m = model.constraints(numbers) + model.objective_defs
    g_opt, m_opt = best(g, gold.objective, sense), best(m, model.objective, model.sense)
    try:
        return plans(g + [gold.objective == g_opt], gold.canon) == plans(m + [model.objective == m_opt], model.canon)
    except TooMany:
        return None


def facts(problem):
    """For the report: whether the problem has a plan, its optimum and number of plans."""
    mod = problem.module
    gold = mod.build()
    cons = gold.constraints(list(mod.NUMBERS))
    has_plan = sat(cons)
    out = {"has_plan": has_plan}
    if has_plan:
        try:
            out["plans"] = len(plans(cons, gold.canon))
        except TooMany:
            out["plans"] = f">{LIMIT}"
        if mod.GOAL:
            opt = best(cons, gold.objective, mod.GOAL)
            out["optimum"] = opt
            out["optimal plans"] = len(plans(cons + [gold.objective == opt], gold.canon))
    return out


if __name__ == "__main__":
    for arg in sys.argv[1:]:
        domain, pid = arg.split("/")
        print(arg, facts(G.load(domain, pid)))
