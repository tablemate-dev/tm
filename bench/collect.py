"""Problems from the downloaded collections (collections/, git-ignored), with their gold answer.

    python -m bench.collect --list              the candidates, by domain
    python -m bench.collect --write [--per 10]  write the kept ones (ACCEPTED below)

Two sources. text2zinc (collections/text2zinc/text2zinc.csv) gathers and de-duplicates NL4OPT,
MAMO, IndustryOR, NLP4LP, ComplexOR, CSPLib and hakank's models; LLMOPT and Chain-of-Experts
repackage the same sets, and learn2zinc has no answers. OptMATH (collections/OptMATH, 1.7 GB)
is synthetic: each problem comes with a gurobipy model and its optimal value; one problem per
template is kept, as many differ only in their numbers.

A problem's text is the collection's own, verbatim: its description, and for text2zinc's curated
sources, whose numbers are in a data file, each parameter's definition and value, as the
collection lists them. Its gold is the collection's optimal value only, so these problems are
judged by their answer (judge.py).

Kept: optimization problems with an integer optimum, integer data, decisions that are whole
numbers (a model without float or continuous variables, or a text that says so), and a size that
a request can state (and CLP(FD) can solve). Each is put in one of the benchmark's domains, in
production (how much of each product to make, mix, buy or ship), or in puzzles. A candidate goes
in only once it has been read and its optimum re-solved independently (ACCEPTED, REJECTED):
the collections' values are sometimes wrong.
"""
import argparse
import csv
import hashlib
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "collections" / "text2zinc" / "text2zinc.csv"
TEXTS = ROOT / "problems"
GOLD = Path(__file__).resolve().parent / "gold"
SPLIT = Path(__file__).resolve().parent / "split.json"
OPTMATH = ROOT / "collections" / "OptMATH" / "OptMATH-Train.jsonl"
OPTMATH_WORDS = 350          # its texts are long; shorter ones are also smaller problems

CURATED = {"hakank", "nlp4lp", "complexor", "csplib", "lpwp"}
SHORT = {"cardinal_operations_mamo": "mamo", "cardinal_operations_nl4opt": "nl4opt",
         "cardinal_operations_industryor": "industryor"}
MAX_WORDS = 450
MAX_NUMBER = 100_000

# The first rule that matches the name and description decides the domain.
DOMAINS = [
    ("routing", r"travel(l)?ing salesman|\btsp\b|vehicle routing|\broutes?\b|shortest path|visit each|\bcities\b.*\bvisit"),
    ("jobshop", r"job[- ]?shop|flow[- ]?shop|machines?\b.*\bjobs?\b|\bjobs?\b.*\bmachines?\b|makespan|tardiness"),
    ("rostering", r"\bnurses?\b|\bshifts?\b|roster|staffing|\bdrivers?\b.*\bshifts?|crew"),
    ("facility", r"facility location|warehouses? to open|\bp-median|open(ing)? (a |the )?(warehouse|facilit|plant|depot|center|centre)|which (warehouses|facilities|plants|sites)"),
    ("packing", r"knapsack|bin[- ]?packing|\bbins?\b|cutting stock|\bpack(ing|ed)? (into|in)\b|\bload(ed|ing)? (into|onto)\b"),
    ("assignment", r"\bassign(ment|ed|s)?\b|\bmatching\b|allocate (each|the) (worker|person|employee|task)"),
    ("inventory", r"inventory|\bstock\b|backlog|storage cost|holding cost|lot[- ]?sizing|each (month|week|quarter|period)"),
    ("scheduling", r"schedul|timetabl|\bsequenc|landing time|deadline|\bprecedence|\btasks?\b"),
    ("production", r"produc|manufactur|\bprofit|\bmix\b|blend|\bdiet\b|nutri|\bfactory|\bplant\b|ingredient|\bcrops?\b|\bacres?\b|\bunits? of\b"),
]

# Problems the rules put in the wrong domain: id -> its domain, or None to leave it out.
OVERRIDES = {
    "hakank-movie-rating-prediction": None,                 # a prediction exercise
    "hakank-bridges-to-somewhere": None,                    # needs its picture
    "hakank-job-scheduling-and-assignment": None,           # describes a model, not a request
    "hakank-balanced-academic-curriculum-problem": None,    # the same as csplib's
    "hakank-house-building-schedule-optimization": None,    # the same as house-building-scheduling
    "csplib-balanced-academic-curriculum-problem": "scheduling",
    "hakank-house-building-scheduling": "scheduling",
    "hakank-newspaper-reading-schedule-optimization": "jobshop",
    "hakank-actor-scene-scheduling": "scheduling",
    "hakank-bus-scheduling-optimization": "rostering",
    "nlp4lp-cafeteria-staff-scheduling": "rostering",
    "complexor-aircraft-assignment-problem": "assignment",
    "csplib-template-design-for-printing": "packing",
    "hakank-water-bucket-problem": "puzzles",
    "hakank-lichtenstein-coloring-problem": "puzzles",
    "hakank-maximum-rectangle-area-from-segments": "puzzles",
    "nlp4lp-soybean-transportation-optimization": "production",
    "hakank-cruise-ticket-profit-maximization": "production",
    "nlp4lp-auto-parts-manufacturer-optimization-2": "production",
}

# Shorter names for some kept problems, by the name made from the collection's title (candidates),
# which OVERRIDES and the order in chosen still go by. ACCEPTED, the files and split.json have the short ones.
NAMES = {
    "complexor-capacitated-facility-location": "complexor-facility-location",
    "csplib-balanced-academic-curriculum-problem": "csplib-academic-curriculum",
    "csplib-bus-driver-scheduling": "csplib-bus-driver",
    "csplib-warehouse-location-problem": "csplib-warehouse-location",
    "hakank-coin-puzzle": "hakank-coin",
    "hakank-conference-timetable-construction": "hakank-conference-timetable",
    "hakank-equal-vision-puzzle": "hakank-equal-vision",
    "hakank-five-puzzle": "hakank-five",
    "hakank-gardner-s-sum-square-problem": "hakank-gardner-sum-square",
    "hakank-kidney-exchange-optimization": "hakank-kidney-exchange",
    "hakank-maximum-clique": "hakank-clique",
    "hakank-maximum-density-still-life": "hakank-still-life",
    "hakank-minimum-difference-with-unique-digits": "hakank-unique-digits",
    "hakank-rogo-puzzle": "hakank-rogo",
    "hakank-ski-assignment-optimization": "hakank-ski-assignment",
    "hakank-smallest-number-with-persistence-five": "hakank-persistence-five",
    "nlp4lp-consultant-assignment-optimization": "nlp4lp-consultant-assignment",
    "nlp4lp-hospital-night-shift-scheduling": "nlp4lp-hospital-night-shift",
    "nlp4lp-knapsack-problem": "nlp4lp-knapsack",
    "nlp4lp-seaport-container-management": "nlp4lp-seaport-container",
    "nlp4lp-traveling-salesman-problem": "nlp4lp-traveling-salesman",
    "nlp4lp-warehouse-stock-management-2": "nlp4lp-warehouse-stock",
}

# The candidates read one by one (December 16), each optimum re-solved with an independent CPMpy model:
# those kept, with their domain, and those left out, with why. Unread problems are in neither;
# --write takes only the kept ones.
ACCEPTED = {
    "hakank-kidney-exchange": "assignment",
    "hakank-ski-assignment": "assignment",
    "nlp4lp-consultant-assignment": "assignment",
    "optmath-172115": "assignment",
    "optmath-2293": "assignment",
    "optmath-33115": "assignment",
    "optmath-64449": "assignment",
    "optmath-81028": "assignment",
    "optmath-81855": "assignment",
    "complexor-facility-location": "facility",
    "csplib-warehouse-location": "facility",
    "optmath-130216": "facility",
    "optmath-154767": "facility",
    "optmath-155064": "facility",
    "optmath-176732": "facility",
    "optmath-200388": "facility",
    "optmath-27913": "facility",
    "optmath-29766": "facility",
    "optmath-54807": "facility",
    "optmath-55399": "facility",
    "optmath-7523": "facility",
    "optmath-92177": "facility",
    "nlp4lp-seaport-container": "inventory",
    "nlp4lp-warehouse-stock": "inventory",
    "optmath-113562": "inventory",
    "optmath-13900": "inventory",
    "optmath-28244": "inventory",
    "optmath-96551": "inventory",
    "optmath-127326": "jobshop",
    "optmath-13214": "jobshop",
    "optmath-2270": "jobshop",
    "optmath-90031": "jobshop",
    "nlp4lp-knapsack": "packing",
    "optmath-129291": "packing",
    "optmath-131164": "packing",
    "optmath-136395": "packing",
    "optmath-14059": "packing",
    "optmath-142125": "packing",
    "optmath-200437": "packing",
    "optmath-29608": "packing",
    "optmath-34118": "packing",
    "optmath-35082": "packing",
    "optmath-37428": "packing",
    "optmath-473": "packing",
    "optmath-55878": "packing",
    "optmath-6062": "packing",
    "optmath-71878": "packing",
    "optmath-87281": "packing",
    "optmath-9122": "packing",
    "optmath-91333": "packing",
    "mamo-07d24b": "production",
    "mamo-0d6d12": "production",
    "mamo-0dcbc2": "production",
    "mamo-27dcc4": "production",
    "mamo-4b4539": "production",
    "mamo-550f77": "production",
    "mamo-66ac5f": "production",
    "mamo-6fa032": "production",
    "mamo-725dae": "production",
    "mamo-7f8a9c": "production",
    "mamo-960cd0": "production",
    "mamo-a1d029": "production",
    "mamo-d21685": "production",
    "mamo-dc3f4d": "production",
    "mamo-e53672": "production",
    "mamo-e6a04b": "production",
    "mamo-ef114c": "production",
    "mamo-f50a28": "production",
    "mamo-ff504d": "production",
    "optmath-3781": "production",
    "optmath-37992": "production",
    "optmath-40386": "production",
    "optmath-76132": "production",
    "hakank-coin": "puzzles",
    "hakank-equal-vision": "puzzles",
    "hakank-five": "puzzles",
    "hakank-gardner-sum-square": "puzzles",
    "hakank-golomb-rulers": "puzzles",
    "hakank-magno-puzzle": "puzzles",
    "hakank-clique": "puzzles",
    "hakank-still-life": "puzzles",
    "hakank-maximum-rectangle-area-from-segments": "puzzles",
    "hakank-unique-digits": "puzzles",
    "hakank-rogo": "puzzles",
    "hakank-seam-carving": "puzzles",
    "hakank-persistence-five": "puzzles",
    "csplib-bus-driver": "rostering",
    "nlp4lp-hospital-night-shift": "rostering",
    "optmath-124534": "rostering",
    "optmath-147764": "rostering",
    "optmath-45718": "rostering",
    "optmath-55060": "rostering",
    "optmath-59614": "rostering",
    "optmath-6205": "rostering",
    "optmath-67321": "rostering",
    "nlp4lp-traveling-salesman": "routing",
    "optmath-11602": "routing",
    "optmath-137086": "routing",
    "optmath-158665": "routing",
    "optmath-48987": "routing",
    "optmath-5048": "routing",
    "optmath-55588": "routing",
    "optmath-66586": "routing",
    "optmath-81324": "routing",
    "optmath-94055": "routing",
    "csplib-academic-curriculum": "scheduling",
    "hakank-conference-timetable": "scheduling",
    "optmath-121096": "scheduling",
    "optmath-31786": "scheduling",
    "optmath-49189": "scheduling",
    "optmath-97543": "scheduling",
}

REJECTED = {
    "complexor-aircraft-assignment-problem": "demand is said in aircraft but meant in passengers",
    "complexor-aircraft-landing-problem": "Single-runway MILP gives 556, gold 14915 implausible",
    "complexor-vehicle-routing-problem-with-time-window": "Depot distances/travel times missing; windows odd",
    "csplib-rehearsal-scheduling-problem": "text says 9 pieces and 5 players, data has 5 and 3",
    "csplib-template-design-for-printing": "gold 418 is pressings; the text asks the surplus (97)",
    "hakank-7735c5": "Compatibility scores missing; only n given",
    "hakank-abbott-s-window-puzzle": "Arrays a-f not given; model description",
    "hakank-bridge-and-torch-problem": "Text/data conflict; gold 4 implausible (3 persons need 6)",
    "hakank-carpool-fairness": "Fractional obligations; deviation measure unspecified, gold 3 unclear",
    "hakank-change-making-problem": "Denominations missing; gold 1 contradicts example (4 coins)",
    "hakank-contracting-costs-puzzle": "Equations give unique total 7500, gold 8400",
    "hakank-cumulative-scheduling-constraint": "No task data; describes constraint",
    "hakank-dudeney-s-bishop-placement-problem-ii": "As stated 64 bishops trivially feasible; gold 14",
    "hakank-dudeney-s-queen-placement": "Original queens placement not given",
    "hakank-house-building-scheduling": "Cumulative height limit not given",
    "hakank-investment-portfolio-optimization": "Return table not included",
    "hakank-job-shop-scheduling-3": "job_order encoding ambiguous; sequence reading gives 137",
    "hakank-joshua-and-his-rats-puzzle": "as written infeasible; gold needs an absolute difference",
    "hakank-knapsack-problem-for-mountain-trip": "Item weights and values not listed",
    "hakank-knight-rescue-in-sangraal": "Free/recovery times not given; duplicate Sangraal scheduling",
    "hakank-lichtenstein-coloring-problem": "Adjacency/enclave data missing; model description",
    "hakank-m12-puzzle-solver": "Initial configuration and permutations not given",
    "hakank-minimal-weekly-staffing-cost": "Daily demand values empty",
    "hakank-newspaper-reading-schedule-optimization": "Reading durations not given",
    "hakank-non-dominating-queens-puzzle": "5 non-attacking queens cover all 25; gold 22",
    "hakank-peacable-queens": "Model description; n=8 optimum is 9 (A250000), gold 8",
    "hakank-resource-constrained-scheduling": "gold 23 assumes times from 1; from 0 the optimum is 22",
    "hakank-sangraal-knights-scheduling": "Recovery time per knight not specified",
    "hakank-water-bucket-problem": "Known minimum is 7 transfers, gold 8",
    "industryor-5144be": "Rules contradictory (contracts start month 1, no excess)",
    "industryor-d9d656": "ambiguous: a tour of all cities (35) or two others (34)",
    "mamo-fc3bd1": "Constraint wording ambiguous (\"twice as much as that subtracted\")",
    "nlp4lp-auto-parts-manufacturer-optimization-3": "Single-period product mix; natural model gives 7080, not 7120",
    "nlp4lp-cafeteria-staff-scheduling": "6-day cycle vs 5+2 pattern inconsistent; gold unclear",
    "nlp4lp-police-shift-scheduling": "ambiguous wrap-around of the last shift (16620 or 16660)",
    "nlp4lp-production-and-inventory-schedule-optimi-2": "Switch cost semantics undefined; gold unreproducible",
    "optmath-103193": "Employee 4 availability vague: usable gives 5; gold 6 excludes it.",
    "optmath-10433": "Machine assignment of operations not given.",
    "optmath-110419": "Machine assignment of operations not given.",
    "optmath-112036": "Says 6 shifts, demands only for 2; computed 902 vs gold 901.",
    "optmath-11550": "Found 2845 (feasible plan verified by hand), gold 2859.",
    "optmath-116714": "Machine assignment of operations not given.",
    "optmath-118775": "Machine assignment of operations not given.",
    "optmath-125250": "Weekly costs given only as ranges.",
    "optmath-126736": "Cutting stock; pattern contributions given only for Pattern 0.",
    "optmath-1272": "Machines unspecified; single shared machine reading gives 6, not 4.",
    "optmath-127293": "Shipping costs only given for Facility 0.",
    "optmath-132978": "Found 5409 (feasible plan verified by hand), gold 5565.",
    "optmath-135799": "Costs and demands given only as ranges.",
    "optmath-146410": "Set multi-cover; most of 46 task requirements elided ('and so on').",
    "optmath-146756": "Operation counts and machine assignments not given.",
    "optmath-1521": "Computed optimum 114 (6 assigned cost 14 + 1 unfilled), gold 115.",
    "optmath-16314": "Period costs given only as ranges.",
    "optmath-178923": "Machine assignment of operations not given.",
    "optmath-183479": "Per-employee preference costs not given (only range 1-4).",
    "optmath-185105": "Set multi-cover; most of 42 element requirements elided.",
    "optmath-190781": "Machine assignment of operations not given.",
    "optmath-19221": "Machines unspecified; single shared machine reading gives 6, not 4.",
    "optmath-19690": "Most capacities and costs elided ('defined similarly', 'and so on').",
    "optmath-36730": "Number of products, operations and machine assignments not given.",
    "optmath-41877": "Per producer-contract costs given only as ranges.",
    "optmath-4247": "Most pairwise separation times not given (only range 3-4).",
    "optmath-5979": "Startup rules/initial state vague; gold needs 2 free Type-1 starts; unit commitment.",
    "optmath-62179": "Machine assignment of operations not given.",
    "optmath-74138": "Per-employee preference costs not given (only range 1-4).",
    "optmath-85646": "Machine assignment of operations not given.",
}

INTEGER_WORDS = r"\binteger|\bwhole (number|unit)|indivisible|cannot be (split|fraction)|non-?fractional|discrete|whole numbers"


# --- reading text2zinc ----------------------------------------------------------------------------

def records():
    yield from text2zinc()
    yield from optmath()


def text2zinc():
    csv.field_size_limit(10 ** 9)
    with SOURCE.open(newline="") as f:
        for row in csv.DictReader(f):
            spec = json.loads(row["input.json"])
            meta = spec.get("metadata", {})
            yield {"collection": "text2zinc", "row": row, "spec": spec, "source": meta.get("source", ""),
                   "name": meta.get("name", ""), "identifier": meta.get("identifier", ""),
                   "meta_domain": meta.get("domain", ""), "sense": meta.get("objective", ""),
                   "objective": objective_of(row), "description": spec.get("description", "").strip()}


def objective_of(row):
    try:
        value = float(json.loads(row["output.json"]).get("_objective"))
    except (ValueError, TypeError, json.JSONDecodeError):
        return None
    return int(round(value)) if abs(value - round(value)) < 1e-6 else None


_OPTMATH = []
FORMULATION = re.compile(r"\\\(|[Dd]ecision variables? (include|are|x)|binary variables? \\\(|x\[i")


def optmath():
    """OptMATH's training set: synthetic problems, each with a gurobipy model and its optimal value.
    The filters are applied while reading (1.7 GB), and only the first problem of each template is
    kept (many differ only in their numbers)."""
    if not _OPTMATH and OPTMATH.exists():
        templates = set()
        with OPTMATH.open() as f:
            for line, raw in enumerate(f, 1):
                r = json.loads(raw)
                text = r["input"].split("# Note:")[0].replace("# Question:", "").strip()
                code = r["output"]
                try:
                    value = float(r.get("answer"))
                except (TypeError, ValueError):
                    continue
                reason = None
                if abs(value - round(value)) > 1e-6:
                    reason = "optimum not an integer"
                elif "CONTINUOUS" in code or not re.search(r"GRB\.(INTEGER|BINARY)", code):
                    reason = "continuous decisions"
                elif re.search(r"\d\.\d*[1-9]", text):
                    reason = "fractional data"
                elif FORMULATION.search(text):
                    reason = "states its formulation"   # its variables and constraints: the model, not a request
                elif len(text.split()) > OPTMATH_WORDS:
                    reason = "too long"
                elif any(float(n) > MAX_NUMBER for n in re.findall(r"\d+", text.replace(",", ""))) or abs(value) > MAX_NUMBER * 10:
                    reason = "numbers too large"
                sense = "minimization" if "GRB.MINIMIZE" in code else "maximization" if "GRB.MAXIMIZE" in code else ""
                if reason is None:
                    template = " ".join(re.sub(r"[^a-z ]+", " ", text.lower()).split()[:10])
                    if template in templates:
                        continue
                    templates.add(template)
                _OPTMATH.append({"collection": "optmath", "source": "optmath", "name": "", "identifier": str(line),
                                 "meta_domain": "", "sense": sense, "objective": int(round(value)) if reason is None else None,
                                 "description": text if reason is None else "", "why_not": reason})
    yield from _OPTMATH


# --- MiniZinc data (.dzn) ------------------------------------------------------------------------

class Unreadable(Exception):
    pass


def dzn(text):
    """The assignments of a .dzn file, as {name: value}: ints, floats, booleans, strings, sets,
    ranges (as lists) and arrays (nested lists; array2d/arrayNd reshaped)."""
    text = re.sub(r"%[^\n]*", "", text)
    tokens = re.findall(r"\[\||\|\]|\.\.|-?\d+\.\d+(?:[eE]-?\d+)?|-?\d+|\"[^\"]*\"|[A-Za-z_]\w*|[\[\]{}(),;=|]", text)
    pos = 0

    def peek():
        return tokens[pos] if pos < len(tokens) else None

    def take(expected=None):
        nonlocal pos
        token = peek()
        if token is None or (expected and token != expected):
            raise Unreadable(f"expected {expected}, found {token}")
        pos += 1
        return token

    def items(end):
        out = []
        while peek() != end:
            out.append(value())
            if peek() == ",":
                take(",")
        take(end)
        return out

    def value():
        token = take()
        if token == "[|":
            rows, row = [], []
            while True:
                if peek() == "|]":
                    take()
                    break
                if peek() == "|":
                    take()
                    rows.append(row)
                    row = []
                    continue
                row.append(value())
                if peek() == ",":
                    take(",")
            if row:
                rows.append(row)
            return rows
        if token == "[":
            return items("]")
        if token == "{":
            return items("}")
        if re.fullmatch(r"array\dd", token):
            take("(")
            args = items(")")
            dims = [len(a) if isinstance(a, list) else out.get(a, a) if isinstance(a, str) else a for a in args[:-1]]
            dims = [len(d) if isinstance(d, list) else d for d in dims]
            flat = args[-1]
            for size in reversed(dims[1:]):
                flat = [flat[i:i + size] for i in range(0, len(flat), size)]
            return flat
        if token.startswith('"'):
            return token[1:-1]
        if token in ("true", "false"):
            return token == "true"
        if re.fullmatch(r"-?\d+", token):
            number = int(token)
        elif re.fullmatch(r"-?\d+\.\d+(?:[eE]-?\d+)?", token):
            number = float(token)
        else:
            number = out.get(token, token)
        if peek() == "..":
            take()
            end = take()
            return list(range(int(number), int(out.get(end, end)) + 1))
        return number

    out = {}
    while peek() is not None:
        name = take()
        take("=")
        out[name] = value()
        if peek() == ";":
            take(";")
    return out


def read_dzn(text):
    try:
        return dzn(text)
    except Unreadable:
        raise
    except Exception as e:
        raise Unreadable(f"{type(e).__name__}: {e}") from e


PARAMETER = re.compile(r"^\s*(?:array\s*\[[^\]]*\]\s*of\s+)?(?:int|bool|set of int|string)\s*:\s*(\w+)\s*=\s*(.+)$", re.S)


def model_data(model):
    """The literal parameters of a MiniZinc model ({name: value}), for models that keep their data
    inline; values computed from others are left out."""
    data = {}
    for statement in re.sub(r"%[^\n]*", "", model).split(";"):
        m = PARAMETER.match(statement)
        if not m or re.search(r"\bvar\b", statement):
            continue
        try:
            value = dzn(f"x = {m.group(2)};").get("x")
        except Exception:
            continue
        if numbers_in(value) or isinstance(value, (int, str)):
            if isinstance(value, str) and not value.startswith(("'", '"')) and not re.fullmatch(r"-?\d+", value):
                continue
            data[m.group(1)] = value
    return data


def numbers_in(value):
    if isinstance(value, bool):
        return []
    if isinstance(value, (int, float)):
        return [value]
    if isinstance(value, list):
        return [n for v in value for n in numbers_in(v)]
    return []


def shown(value):
    if isinstance(value, list) and value and all(isinstance(v, list) for v in value):
        return "\n" + "\n".join("  " + ", ".join(shown(x) for x in row) for row in value)
    if isinstance(value, list):
        return ", ".join(shown(v) for v in value)
    if isinstance(value, float) and value.is_integer():
        return str(int(value))
    return str(value)


def text_of(record):
    """The request: the description, and for a curated problem its data, parameter by parameter."""
    if record["source"] not in CURATED:
        return record["description"]
    data = read_dzn(record["row"]["data.dzn"]) or model_data(record["row"]["model.mzn"])
    if not data:
        raise Unreadable("no data")
    lines = [record["description"], "", "Data:"]
    parameters = record["spec"].get("parameters", [])
    for p in parameters:
        if p["symbol"] not in data:
            raise Unreadable(f"no data for {p['symbol']}")
        lines.append(f"- {p['definition']} ({p['symbol']}): {shown(data[p['symbol']])}")
    if not parameters:
        lines += [f"- {name}: {shown(value)}" for name, value in data.items()]
    return "\n".join(lines)


# --- choosing ------------------------------------------------------------------------------------

def why_not(record):
    """None if the problem can be used, else why not."""
    if record["collection"] == "optmath":
        return record["why_not"] or (None if record["sense"] else "no objective sense")
    row = record["row"]
    if row["is_optimization"] != "True" or row["has_verified_obj"] != "True":
        return "not an optimization problem with a verified optimum"
    if objective_of(row) is None:
        return "optimum not an integer"
    if record["sense"] not in ("minimization", "maximization"):
        return "no objective sense"
    try:
        text = text_of(record)
    except Unreadable as e:
        return f"data: {e}"
    if record["source"] in CURATED:
        values = numbers_in(list((read_dzn(row["data.dzn"]) or model_data(row["model.mzn"])).values()))
        if any(isinstance(v, float) and not v.is_integer() for v in values):
            return "fractional data"
        if row["model.mzn"].strip() and re.search(r"\bvar\s+(float|-?\d+\.\d+)", row["model.mzn"]):
            return "float decisions"
        if not row["model.mzn"].strip() and not re.search(INTEGER_WORDS, text, re.I):
            return "decisions not said to be whole"
    else:
        values = [float(n) for n in re.findall(r"(?<![\w.])\d+(?:\.\d+)?(?![\w.])", text.replace(",", ""))]
        if re.search(r"\d\.\d*[1-9]", text):
            return "fractional data"
        if not re.search(INTEGER_WORDS, text, re.I):
            return "decisions not said to be whole"
    if any(abs(v) > MAX_NUMBER for v in values) or abs(record["objective"]) > MAX_NUMBER * 10:
        return "numbers too large"
    if len(text.split()) > MAX_WORDS:
        return "too long"
    if len(record["description"].split()) < 25 or re.search(r"INPUT FORMAT|PROBLEM TYPE", record["description"]):
        return "no description"
    return None


PUZZLES = r"puzzle|games|number theory|combinatorial math|^mathematics$|recreational"


def domain_of(record):
    if re.search(PUZZLES, record["meta_domain"].lower()):
        return "puzzles"
    if record["source"] == "cardinal_operations_mamo":
        # MAMO's stories ("allocate resources across X, Y and Z") are all small allocation problems
        return "production"
    text = f"{record['name']} {record['description']}".lower()
    return next((d for d, pattern in DOMAINS if re.search(pattern, text)), None)


def slug(text):
    return re.sub(r"-+", "-", re.sub(r"[^a-z0-9]+", "-", text.lower())).strip("-")


def candidates():
    """[(domain, id, record)] of the usable problems, one per text."""
    seen, out = set(), []
    for record in records():
        if why_not(record):
            continue
        domain = domain_of(record)
        if domain is None:
            continue
        text = text_of(record)
        key = re.sub(r"\W+", "", text.lower())[:300]
        if key in seen:
            continue
        seen.add(key)
        source = SHORT.get(record["source"], record["source"])
        name = slug(record["name"])[:40] if record["source"] in CURATED and record["name"] else \
            record["identifier"] if record["collection"] == "optmath" else hashlib.sha1(text.encode()).hexdigest()[:6]
        out.append((domain, f"{source}-{name}", record))
    ids = {}
    for i, (domain, pid, record) in enumerate(out):
        ids[pid] = ids.get(pid, 0) + 1
        if ids[pid] > 1:
            out[i] = (domain, f"{pid}-{ids[pid]}", record)
    out = [(OVERRIDES.get(pid, domain), pid, record) for domain, pid, record in out]
    return [c for c in out if c[0]]


def chosen(per):
    """Up to per problems a domain: curated ones first (their structure is richer), then by a
    stable hash of the id, so the choice is spread over the sources."""
    by_domain = {}
    for domain, pid, record in candidates():
        by_domain.setdefault(domain, []).append((pid, record))
    rank = lambda item: (item[1]["source"] not in CURATED, hashlib.sha1(item[0].encode()).hexdigest())
    out = {}
    for domain, items in sorted(by_domain.items()):
        bases, kept = set(), []
        for pid, record in sorted(items, key=rank):
            base = re.sub(r"-\d+$", "", pid.split("-", 1)[1])
            if base not in bases:
                bases.add(base)
                kept.append((NAMES.get(pid, pid), record))
        out[domain] = kept[:per]
    return out


def reviewed(per):
    """The kept problems, up to per a domain (the same order as chosen)."""
    out = {}
    for domain, items in chosen(10 ** 6).items():
        for pid, record in items:
            if pid in ACCEPTED:
                out.setdefault(ACCEPTED[pid], []).append((pid, record))
    return {d: items[:per] for d, items in sorted(out.items())}


def write(per):
    """The kept problems, and nothing else of the collections: those written before and no longer
    chosen are removed (the benchmark's own problems are left alone)."""
    split = json.loads(SPLIT.read_text())
    keep = {pid for items in reviewed(per).values() for pid, _ in items}
    for gold in GOLD.glob("*/*.json"):
        raw = json.loads(gold.read_text())
        if "collection" in raw and gold.stem not in keep:
            gold.unlink()
            (TEXTS / gold.parent.name / f"{gold.stem}.txt").unlink(missing_ok=True)
            for half in split.get(gold.parent.name, {}).values():
                if gold.stem in half:
                    half.remove(gold.stem)
    for domain, items in reviewed(per).items():
        (TEXTS / domain).mkdir(parents=True, exist_ok=True)
        (GOLD / domain).mkdir(parents=True, exist_ok=True)
        halves = split.setdefault(domain, {"dev": [], "heldout": []})
        placed = {half: sum(pid in halves[half] for pid, _ in items) for half in ("dev", "heldout")}
        for pid, record in sorted(items, key=lambda item: item[0]):
            (TEXTS / domain / f"{pid}.txt").write_text(text_of(record).strip() + "\n")
            gold = {"collection": record["collection"], "source": record["source"], "identifier": record["identifier"],
                    "name": record["name"], "sense": "min" if record["sense"] == "minimization" else "max",
                    "objective": record["objective"]}
            (GOLD / domain / f"{pid}.json").write_text(json.dumps(gold, indent=1, ensure_ascii=False) + "\n")
            # a problem stays in its half, whatever its name; a new one goes in the smaller
            if pid not in halves["dev"] + halves["heldout"]:
                half = min(("dev", "heldout"), key=placed.get)
                halves[half].append(pid)
                placed[half] += 1
        print(f"{domain:12} {len(items)}")
    SPLIT.write_text(json.dumps(split, indent=1, ensure_ascii=False) + "\n")


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--list", action="store_true")
    ap.add_argument("--write", action="store_true")
    ap.add_argument("--per", type=int, default=10)
    args = ap.parse_args(argv)
    if args.list:
        from collections import Counter
        reasons = Counter(why_not(r) or "kept" for r in records())
        print(dict(reasons.most_common()))
        for domain, items in chosen(10 ** 6).items():
            print(f"\n== {domain} ({len(items)})")
            for pid, record in items[:args.per]:
                print(f"  {pid:40} {record['meta_domain'][:25]:25} {record['description'][:90]!r}")
    if args.write:
        write(args.per)
    return 0


if __name__ == "__main__":
    sys.exit(main())
