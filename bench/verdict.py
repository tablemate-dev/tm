"""The plan a model found, against its problem's gold: is it right, and is it the best one?

    verdict(domain, pid, answer)   -> dict, ready for JSON

answer is service.pl's answer for the model (the best plan as tables of rows, or no plan). Only
the plan is judged, not the model, so the table can have any shape that keeps the request's names
for things: for a schedule, a row per task with its day, or a row per task and day with a chosen
0/1; for a roster, a row per person and shift with a chosen 0/1, or a chosen person per shift, or
a chosen shift per person. The other domains read the plan with their gold module's decode().

    {status: "ok", right, optimal, broken: [{number, text}] or null, note}
    {status: "unreadable", note}        the plan's rows can't be read as the request's decisions
    {status: "none" | "error", error}
"""
import re

from . import gold as G
from . import meaning as M
from .judge import Unjudgeable

PERIOD_WORDS = ("day", "slot", "week", "sprint", "semester", "window", "stage", "session", "period", "time")


def verdict(domain, pid, answer):
    try:
        problem = G.load(domain, pid)
    except FileNotFoundError:
        return {"status": "none", "error": f"no gold for {domain}/{pid}"}
    texts = dict(re.findall(r"^(\d+)\.\s+([^\n]+)", problem.text(), re.M))
    status = (answer or {}).get("status")
    try:
        if isinstance(problem, G.AnswerProblem):
            out = by_answer(problem, answer, status)
        elif isinstance(problem, G.PyProblem):
            out = by_plans(problem, answer, status)
        else:
            out = by_values(problem, answer, status)
    except Unjudgeable as e:
        return {"status": "unreadable", "note": f"The plan can't be read as the request's decisions: {e}"}
    if out.get("broken"):
        out["broken"] = [{"number": n, "text": texts.get(str(n), "")} for n in out["broken"]]
    return {"status": "ok", **out}


def by_answer(problem, answer, status):
    """A collection's problem: gold has the optimal value only, so the plan itself can't be checked."""
    best = problem.objective
    if status != "sat":
        return {"right": False, "optimal": None, "broken": None,
                "note": "The model finds no plan, but the request has one: some constraint forbids too much."}
    value = answer.get("objective")
    if value == best:
        return {"right": True, "optimal": True, "broken": None,
                "note": f"The plan's goal value is {value}, the best one. (Only the value is checked: gold has no plan.)"}
    return {"right": False, "optimal": False, "broken": None,
            "note": f"The plan's goal value is {value}; the best is {best}. (Only the value is checked: gold has no plan.)"}


def no_plan(has_plan):
    if has_plan:
        return {"right": False, "optimal": None, "broken": None,
                "note": "The model finds no plan, but the request has one: some constraint forbids too much."}
    return {"right": True, "optimal": None, "broken": None, "note": "Right: the request has no plan."}


def summary(right, optimal, broken, value=None, best=None):
    if not right:
        if broken:
            listed = ", ".join(map(str, broken))
            return f"The plan breaks requirement{'s' if len(broken) > 1 else ''} {listed}."
        return "The plan breaks some requirement of the request."
    if optimal is False:
        detail = f" (its goal value is {value}; the best is {best})" if value is not None and best is not None else ""
        return f"The plan meets every requirement, but it is not the best one{detail}."
    return "The plan meets every requirement" + (" and is the best one." if optimal else ".")


# --- scheduling and rostering: gold's decisions, read from the plan's rows ---------------------------

def by_values(problem, answer, status):
    g = G.Gold(problem)
    if status != "sat":
        return no_plan(g.feasible(problem.numbers))
    rows = plan_rows(answer)
    values = schedule(problem, rows) if problem.domain == "scheduling" else roster(problem, rows)
    right, value = g.check_values(values)
    broken = None if right else [n for n in problem.numbers if not holds(g, [n], values)]
    optimal = best = None
    if right and problem.goal:
        best = g.optimum()
        optimal = value == best
    return {"right": right, "optimal": optimal, "broken": broken,
            "note": summary(right, optimal, broken, value, best)}


def holds(g, numbers, values):
    m, names, _ = g.model(numbers, False)
    m += [names[k] == v for k, v in values.items()]
    return bool(m.solve(solver="ortools"))


def schedule(problem, rows):
    """{task: period}: a row per task with its chosen period, or a row per task and period (a given
    number) with a chosen 0/1."""
    tasks = problem.raw["tasks"]
    by_name = {G.normal(t): t for t in tasks}
    found = {}
    for row in rows:
        named = {by_name[g] for g in row.given if isinstance(g, str) and g in by_name}
        if len(named) != 1:
            continue                                # another table's row (days, for instance)
        task = named.pop()
        if not row.cells:
            continue                                # a data-only row (durations, for instance)
        numbers = [c for c in row.cells if isinstance(c[1], int)]
        if len(numbers) != 1:
            raise Unjudgeable(f"the row for {task} has {len(numbers)} chosen numbers; it needs one")
        column, chosen = numbers[0]
        is_period = lambda name: any(w in G.normal(name) for w in PERIOD_WORDS)
        periods = [v for k, v in row.fields.items() if isinstance(v, int) and is_period(k)]
        if not periods and not is_period(column or ""):
            given_numbers = [v for v in row.fields.values() if isinstance(v, int)]
            periods = given_numbers if chosen in (0, 1) and len(given_numbers) == 1 else []
        if periods:                                 # a row per task and period: chosen is 0/1
            if len(periods) != 1:
                raise Unjudgeable(f"the row for {task} has several given numbers; can't tell which is the period")
            if chosen not in (0, 1):
                raise Unjudgeable(f"the row for {task} and {periods[0]} has {chosen}, not 0 or 1")
            if chosen:
                found.setdefault(task, []).append(periods[0])
        else:
            found.setdefault(task, []).append(chosen)
    for task in tasks:
        if len(found.get(task, [])) != 1:
            got = found.get(task, [])
            raise Unjudgeable(f"the plan gives {task} {'no period' if not got else 'the periods ' + ', '.join(map(str, got))}; "
                              "each task needs exactly one")
    return {t: found[t][0] for t in tasks}


def roster(problem, rows):
    """{(person, shift): 0/1}: rows per person and shift with a chosen 0/1, or a chosen person per
    shift, or a chosen shift per person."""
    people = {G.normal(p): p.lower() for p in problem.raw["people"]}
    shifts = {G.normal(s): s.lower() for s in problem.raw["shifts"]}
    works = set()
    for row in rows:
        ps = {people[g] for g in row.given if isinstance(g, str) and g in people}
        ss = {shifts[g] for g in row.given if isinstance(g, str) and g in shifts} or spelled(row.given, shifts)
        if len(ps) > 1 or len(ss) > 1:
            raise Unjudgeable(f"the row {row.given} names several people or shifts")
        if not ps and not ss:
            continue
        cells = row.cells
        if len(cells) != 1:
            raise Unjudgeable(f"the row {row.given} has {len(cells)} chosen values; it needs one")
        v = cells[0][1]
        if ps and ss:
            if v not in (0, 1):
                raise Unjudgeable(f"the row {row.given} has {v}, not 0 or 1")
            if v:
                works.add((ps.pop(), ss.pop()))
        elif ss and isinstance(v, str) and v in people:
            works.add((people[v], ss.pop()))
        elif ps and isinstance(v, str) and v in shifts:
            works.add((ps.pop(), shifts[v]))
        elif v in (0, 1):
            raise Unjudgeable(f"the row {row.given} names a {'person' if ps else 'shift'} but no "
                              f"{'shift' if ps else 'person'} of the request ({', '.join(sorted(shifts.values() if ps else people.values()))})")
        else:
            raise Unjudgeable(f"the row {row.given} has {v}, which is neither 0/1 nor a person or shift of the request")
    return {(p, s): int((p, s) in works) for p in people.values() for s in shifts.values()}


def spelled(given, names):
    """The names spelled by adjacent given values: (Sat, Morning) for the shift SatMorning."""
    words = [g if isinstance(g, str) else str(g) for g in given]
    return {names["".join(words[i:j])] for i in range(len(words)) for j in range(i + 2, len(words) + 1)
            if "".join(words[i:j]) in names}


# --- the other domains: the gold module decodes the plan --------------------------------------------

def by_plans(problem, answer, status):
    mod = problem.module
    gold = mod.build()
    numbers = list(mod.NUMBERS)
    if status != "sat":
        return no_plan(M.sat(gold.constraints(numbers)))
    canon = mod.decode(plan_rows(answer))
    try:
        right = canon in M.plans(gold.constraints(numbers), gold.canon)
    except M.TooMany:
        return {"right": None, "optimal": None, "broken": None, "note": "Can't check: the request has too many plans."}
    optimal = None
    if right and mod.GOAL:
        opt = M.best(gold.constraints(numbers), gold.objective, mod.GOAL)
        optimal = canon in M.plans(gold.constraints(numbers) + [gold.objective == opt], gold.canon)
    # no requirement is named: gold's canonical plan leaves out derived choices (which sites are
    # open, say), so leaving a requirement out to find the broken one can blame the wrong one
    return {"right": right, "optimal": optimal, "broken": None, "note": summary(right, optimal, None)}


# --- the plan's rows ---------------------------------------------------------------------------------

def plan_rows(answer):
    """meaning.Row for each row of service.pl's plan tables: given values (names normalized) and
    the chosen ones, by column. With an ANSWER, only the rows of the tables it names."""
    rows = []
    shown = answer.get("answer_tables")
    for table in answer.get("tables", []):
        if shown and table.get("name") is not None and table["name"] not in shown:
            continue
        unknown = set(table.get("unknown", []))
        for values in table["rows"]:
            given, cells, fields = [], [], {}
            for column, value in zip(table["columns"], values):
                if isinstance(value, list):         # a list doesn't name the row
                    continue
                value = value if isinstance(value, int) else G.normal(str(value))
                if column in unknown:
                    cells.append((column, value))
                else:
                    given.append(value)
                    fields[column] = value
            rows.append(M.Row(given, cells, table.get("name"), fields))
    return rows
