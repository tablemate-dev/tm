"""The judge must accept the references and reject models that differ from gold in any requirement.

    .venv/bin/python -m unittest bench.test_judge
"""
import tempfile
import unittest
from concurrent.futures import ThreadPoolExecutor
from contextlib import redirect_stderr
from io import StringIO
import json
import re
from pathlib import Path
from unittest.mock import patch

from . import judge as J
from . import gold as G
from . import llm as LLM
from . import meaning as M
from . import run as RN

MODELS = J.MODELS


def constraint_label(domain, pid, number):
    name = json.loads(J.NAMES.read_text())[f"{domain}/{pid.replace('_', '-')}"][number - 1]
    return "CONSTRAINT " + (name if isinstance(name, str) else name[0])         # the first of several


def judged(domain, pid, edit):
    """The scores of a reference model after an edit (old, new) of its text."""
    source = MODELS / domain / f"{pid}.tm"
    text = source.read_text()
    old, new = edit
    assert old in text, old
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp) / domain / f"{pid}.tm"
        path.parent.mkdir()
        path.write_text(text.replace(old, new))
        return J.judge(J.problem_of(path), J.export(path))


class JudgeTest(unittest.TestCase):
    def test_auxiliaries_from_independent_blocks_do_not_collide(self):
        with patch("bench.judge.id", return_value=42, create=True):
            first = J.Block([{"f": "#=", "a": [{"v": "a0"}, 1]}], {})
            second = J.Block([{"f": "#=", "a": [{"v": "a0"}, 2]}], {})
        self.assertTrue(M.sat(first.defs + second.defs))

    def test_a_square(self):
        for n, square, holds in [(-3, 9, True), (3, 9, True), (3, 6, False)]:
            with self.subTest(n=n, square=square):
                b = J.Block([{"f": "#=", "a": [{"v": "a0"}, n]}, {"f": "#=", "a": [{"f": "^", "a": [{"v": "a0"}, 2]}, square]}], {})
                self.assertEqual(M.sat(b.defs + [b.holds()]), holds)

    def test_a_remainder_goes_from_0_up(self):
        def block(n, rest):
            return J.Block([{"f": "#=", "a": [{"v": "a0"}, n]},
                            {"f": "#=", "a": [{"f": "mod", "a": [{"v": "a0"}, 3]}, rest]}], {})
        for n, rest, holds in [(5, 2, True), (-1, 2, True), (-1, -1, False), (-3, 0, True), (4, 2, False)]:
            with self.subTest(n=n, rest=rest):
                b = block(n, rest)
                self.assertEqual(M.sat(b.defs + [b.holds()]), holds)

    def test_a_quotient_is_rounded_down(self):
        for n, quotient, holds in [(5, 1, True), (-1, -1, True), (-1, 0, False), (-3, -1, True), (-4, -2, True), (4, 1, True)]:
            with self.subTest(n=n, quotient=quotient):
                b = J.Block([{"f": "#=", "a": [{"v": "a0"}, n]}, {"f": "#=", "a": [{"f": "div", "a": [{"v": "a0"}, 3]}, quotient]}], {})
                self.assertEqual(M.sat(b.defs + [b.holds()]), holds)

    def test_reference_is_correct(self):
        score = judged("scheduling", "chores", ("", ""))
        self.assertTrue(J.ok(score), score)

    def test_a_name_is_judged_as_its_requirement_and_conflicts_are_mapped(self):
        problem = G.load("facility", "clinics")                       # the tables make its first requirement hold
        exported = {"status": "ok", "constraints": {"max_two_clinics": {}, "only_open_clinics": {}},
                    "answer": {"status": "unsat", "conflict": ["max_two_clinics"]}}
        resolved = J.resolve_requirements(problem, exported)
        self.assertEqual((list(resolved["constraints"]), resolved["held"], resolved["answer"]["conflict"]), (["3", "2"], [1], [3]))
        exported["constraints"]["another"] = {}
        self.assertIn("another: not a name of facility/clinics", J.resolve_requirements(problem, exported)["error"])

    def test_a_requirement_said_in_two_constraints(self):
        problem = G.load("rostering", "kitchen")
        aux = {"goals": [{"f": "#=", "a": [{"v": "a0"}, {"v": "r1"}]}]}
        names = ["enough_cooks_at_dinners", "enough_cooks_at_lunches"]
        exported = {"status": "ok", "constraints": dict.fromkeys(names, aux), "answer": {"status": "unsat", "conflict": names[::-1]}}
        resolved = J.resolve_requirements(problem, exported)
        self.assertEqual(resolved["answer"]["conflict"], [1])
        self.assertEqual(resolved["constraints"], {"1": {"goals": aux["goals"] + [{"f": "#=", "a": [{"v": "a0_1"}, {"v": "r1"}]}]}})
        exported["constraints"][names[1]] = {"goals": False}
        self.assertEqual(J.resolve_requirements(problem, exported)["constraints"], {"1": {"goals": False}})
        # each half counts: with a lower number in one, the first requirement is wrong
        for wrong in ("min_dinner = 2", "min_lunch = 1"):
            name = wrong.split()[0]
            score = judged("rostering", "kitchen", (re.search(rf"{name} = \d+", (MODELS / "rostering" / "kitchen.tm").read_text())[0], wrong))
            self.assertFalse(J.ok(score), wrong)

    def test_the_names_are_those_of_the_problems_requirements(self):
        for key, names in json.loads(J.NAMES.read_text()).items():
            if key == "rostering/nurses":                               # it has no gold
                continue
            problem = G.load(*key.split("/"))
            stated = [name for one in names if one for name in ([one] if isinstance(one, str) else one)]
            self.assertEqual(len(stated), len(set(stated)), key)
            self.assertEqual(len(names), len(problem.numbers), key)

    def test_a_conflict_counts_with_what_the_tables_hold(self):
        # every village has a clinic by the table: the conflict is of the other three, and a constraint too many isn't minimal
        for domain, pid, conflict in (("facility", "clinics", [2, 3, 4]), ("assignment", "projects_crowded", [2])):
            path = MODELS / domain / f"{pid}.tm"
            problem, exported = J.problem_of(path), J.export(path)
            self.assertTrue(J.ok(J.judge(problem, exported)), pid)
            self.assertEqual(sorted(J.resolve_requirements(problem, exported)["answer"]["conflict"]), conflict)
            exported["answer"]["conflict"] = list(exported["constraints"])[:len(conflict) + 1] if pid != "clinics" else exported["answer"]["conflict"][:2]
            self.assertFalse(J.judge(problem, exported)["conflict_ok"], pid)

    def test_a_missing_requirement_is_told(self):
        text = (MODELS / "scheduling" / "chores.tm").read_text()
        block = re.search(r"^CONSTRAINT dishes_by_day_2\n(?:[ ]+.*\n)+", text, re.M).group()
        score = judged("scheduling", "chores", (block, ""))
        self.assertIn("the model has constraints [1, 2, 3, 4]", score["numbers"])
        self.assertFalse(J.ok(score))

    def test_benchmark_wants_names(self):
        problem = G.load("scheduling", "chores")
        text = (MODELS / "scheduling" / "chores.tm").read_text()
        label = constraint_label("scheduling", "chores", 1)
        self.assertIn("needs a name", RN.evaluate(problem, text.replace(label, "CONSTRAINT 1"))["error"])
        self.assertIn("not a text in quotes", RN.evaluate(problem, text.replace(label, 'CONSTRAINT "Within 3 days."'))["error"])
        exported = RN.evaluate(problem, text)
        self.assertEqual(exported["status"], "ok", exported)

    def test_plan_only_judges_the_plan_whatever_the_names(self):
        for domain, pid, edit in (("scheduling", "chores", ("max_chores = 2", "max_chores = 1")), ("packing", "vans", ("max_kg = 35", "max_kg = 20"))):
            problem = J.problem_of(MODELS / domain / f"{pid}.tm")
            text = re.sub(r"^CONSTRAINT (\w+)", lambda m: f"CONSTRAINT my_{m.group(1)}",
                          (MODELS / domain / f"{pid}.tm").read_text(), flags=re.M)
            self.assertTrue(J.ok(J.judge(problem, RN.evaluate(problem, text), plan_only=True)), pid)
            wrong = text.replace(*edit, 1)
            self.assertNotEqual(wrong, text)
            self.assertFalse(J.ok(J.judge(problem, RN.evaluate(problem, wrong), plan_only=True)), pid)

    def test_a_collection_problem_is_judged_by_its_optimal_value(self):
        exported = J.export(MODELS / "scheduling" / "chores.tm")         # minimizes, to 2
        judged = lambda sense, value: J.judge(G.AnswerProblem("x", "scheduling", {"sense": sense, "objective": value}), exported)
        self.assertTrue(J.ok(judged("min", 2)))
        self.assertFalse(J.ok(judged("min", 3)))
        self.assertFalse(J.ok(judged("max", 2)))

    @unittest.skipIf(J.missing("minizinc"), J.missing("minizinc"))
    def test_minizinc_answers_like_clpfd(self):
        # one table, several with chosen names (their numbers), and a conflict
        for domain, pid in (("scheduling", "chores"), ("packing", "vans"), ("scheduling", "release_tight")):
            path = MODELS / domain / f"{pid}.tm"
            mine, theirs = J.export(path, solver="minizinc"), J.export(path)
            for key in ("status", "objective", "conflict"):
                self.assertEqual(mine["answer"].get(key), theirs["answer"].get(key), (pid, key))
            self.assertTrue(J.ok(J.judge(J.problem_of(path), mine)), pid)

    def test_lists_in_cells(self):
        # a list of one name isn't taken for the row's own name
        score = judged("scheduling", "chores", ("KNOWN   Chore IN Chores",
                                                "KNOWN (Chore, Likes) IN ((Laundry, (Dishes)), (Dishes, (Laundry, Cooking)), "
                                                "(Shopping, (Cooking)), (Cooking, (Dishes)))"))
        self.assertTrue(J.ok(score), score)

    def test_a_failure_of_minizinc_is_not_the_models(self):
        path = MODELS / "scheduling" / "chores.tm"
        problem, real = J.problem_of(path), J._json_of
        def failing(error):
            return lambda command, timeout: ({"status": "error", "error": error} if command[0] == "node"
                                             else real(command, timeout))
        with patch("bench.judge._json_of", failing("MiniZinc failed: out of memory")):
            exported = J.export(path, solver="minizinc")
        self.assertIsNone(RN.feedback(problem, exported))
        score = J.judge(problem, exported, plan_only=True)
        self.assertEqual((score["answer_ok"], score["unjudgeable"]), (False, "MiniZinc failed: out of memory"))
        with patch("bench.judge._json_of", failing("line 9: found no row")):
            self.assertIn("line 9", RN.feedback(problem, J.export(path, solver="minizinc")))

    def test_a_run_records_statistics_only(self):
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / "run"
            RN.run(["reference"], "full", ["scheduling"], ["release-tight"], 1, 3, out, log=lambda *a, **k: None)
            self.assertEqual(sorted(p.name for p in out.iterdir()), ["config.txt", "results.csv", "summary.md"])
            [record] = RN.read_results(out)
            self.assertTrue(RN.correct(record), record)
            self.assertEqual(record["judged"], "plan")
            self.assertIn("solver clpfd", (out / "config.txt").read_text())
            self.assertIn("| reference | full | scheduling |", (out / "summary.md").read_text())

    def test_replies_are_kept_for_dev_problems_only(self):
        dev = next(p for p in RN.SPLIT["scheduling"]["dev"] if RN.reference_path(G.load("scheduling", p)).exists())
        heldout = next(p for p in RN.SPLIT["scheduling"]["heldout"] if RN.reference_path(G.load("scheduling", p)).exists())
        with tempfile.TemporaryDirectory() as tmp:
            RN.run(["reference"], "full", ["scheduling"], [dev, heldout], 1, 3, Path(tmp), log=lambda *a, **k: None, keep=True)
            [kept] = (Path(tmp) / "replies").iterdir()
            self.assertEqual(kept.name, f"reference-scheduling-{dev}-1.md")
            self.assertIn("## Reply\n\n```\n", kept.read_text())

    def test_tables_first_is_a_message_before_the_models(self):
        problem = G.load("scheduling", "release-tight")
        good, asked = RN.reference_reply(problem, "full"), []

        def attempt(replies, rounds):
            def reply(messages):
                asked.append([m["content"] for m in messages if m["role"] == "user"])
                return replies.pop(0)
            return RN.attempt(LLM.Scripted(reply), problem, "full", rounds, tables_first=True)

        broken = "```\nTABLE\n```"
        record = attempt(["the tables", *[broken] * 4, good], 5)
        self.assertTrue(RN.correct(record), record)
        self.assertEqual((record["rounds"], record["first_answer_ok"]), (6, False))
        tables, model = RN.TABLES_FIRST["tablemate"]
        self.assertTrue(asked[0][0].endswith("\n\n" + tables))
        self.assertNotIn(RN.TASKS["full"], asked[0][0])
        self.assertEqual(asked[1][1:], [model])
        self.assertTrue(asked[2][2].startswith("Reading your model failed"))
        # the tables' reply isn't one of the rounds: the fifth model is the last
        self.assertFalse(attempt(["the tables", *[broken] * 5, good], 5)["usable"])

    def test_only_the_collections_problems_and_the_seed(self):
        with tempfile.TemporaryDirectory() as tmp:
            RN.run(["reference"], "full", ["scheduling"], ["release-tight", "optmath-31786"], 1, 3, Path(tmp),
                   log=lambda *a, **k: None, solver="minizinc", collections=True, first_trial=21)
            [record] = RN.read_results(Path(tmp))
            self.assertEqual((record["problem"], record["trial"]), ("optmath-31786", 21))
            self.assertTrue(RN.correct(record), record)

    def test_quoted_unsatisfiable_model_reports_gold_conflict(self):
        problem = G.load("scheduling", "release-tight")
        code = RN.code_block(RN.reference_reply(problem, "full"))
        score = J.judge(problem, RN.evaluate(problem, code))
        self.assertTrue(score["conflict_ok"], score)
        self.assertTrue(J.ok(score), score)

    def test_strict_order_becomes_loose(self):
        score = judged("scheduling", "chores", ("chores[Chore = Shopping].Day < chores", "chores[Chore = Shopping].Day <= chores"))
        self.assertFalse(score["model_ok"])
        self.assertEqual(score["requirements_ok"], 4)

    def test_bound_on_a_sum_changes(self):
        # the bound ends up in the domain of an auxiliary variable (the sum of a dinner)
        score = judged("rostering", "kitchen", ("min_dinner = 3", "min_dinner = 2"))
        self.assertEqual(score["requirements_ok"], 5)
        self.assertFalse(score["model_ok"])

    def test_bound_on_a_count_changes(self):
        score = judged("scheduling", "conference", ("room_count = 2", "room_count = 3"))
        self.assertEqual(score["requirements_ok"], 6)

    def test_pairing_on_the_wrong_column(self):
        score = judged("rostering", "kitchen", ("roster[Cook = Uma, Day = tom.Day, Meal = tom.Meal]", "roster[Cook = Uma, Day = tom.Day]"))
        self.assertEqual(score["unjudgeable"], None)
        self.assertLess(score["requirements_ok"], 6)

    def test_a_missing_constraint(self):
        text = (MODELS / "scheduling" / "chores.tm").read_text()
        start = text.index(constraint_label("scheduling", "chores", 4))
        end = text.index(constraint_label("scheduling", "chores", 5))
        score = judged("scheduling", "chores", (text[start:end], ""))
        self.assertIsNotNone(score["numbers"])
        self.assertEqual(score["requirements_ok"], 4)
        self.assertFalse(J.ok(score))

    def test_a_wrong_requirement_of_a_problem_without_plan(self):
        # with a horizon of 3, release-tight has a plan. The whole model is compared on the
        # requirements gold can meet together, which leave the horizon out, so it is the answer
        # and the per-requirement check that catch it.
        score = judged("scheduling", "release_tight", ("sprint_count = 2", "sprint_count = 3"))
        self.assertFalse(score["answer_ok"])
        self.assertEqual(score["requirements_ok"], 4)
        self.assertFalse(J.ok(score))

    def test_a_table_without_the_texts_names(self):
        score = judged("rostering", "oncall", ("((Week1, 1), (Week2, 2), (Week3, 3), (Week4, 4))",
                                               "((w1, 1), (w2, 2), (w3, 3), (w4, 4))"))
        self.assertIsNotNone(score["unjudgeable"])
        self.assertFalse(J.ok(score))

    def test_a_condition_on_given_values_inside_mustbe(self):
        # gemma's way of writing "Network and IAM go first", from a smoke run
        score = judged("scheduling", "cloud_migration", (
            """FOREACH first IN services[Service IN (Network, IAM)],
            other IN services[Service NOT IN (Network, IAM)]
    MUSTBE first.Window < other.Window""",
            """FOREACH s IN services
    MUSTBE s.Service = Network OR s.Service = IAM OR s.Window > MAX(services[Service = Network].Window, services[Service = IAM].Window)"""))
        self.assertTrue(J.ok(score), score)

    def test_whenever(self):
        old = "MUSTBE night.Works + roster[Nurse = night.Nurse, Day = night.Day + 1, Part = day].Works <= 1"
        next_ = "LOCAL next = roster[Nurse = night.Nurse, Day = night.Day + 1, Part = day]\n    "
        right = judged("rostering", "ward", (old, next_ + "MUSTBE next.Works = 0 WHENEVER night.Works = 1"))
        self.assertTrue(J.ok(right), right)
        wrong = judged("rostering", "ward", (old, next_ + "MUSTBE night.Works = 1 WHENEVER next.Works = 0"))
        self.assertFalse(J.ok(wrong))

    def test_a_condition_on_chosen_values(self):
        # "Nobody works Saturday evening and then Sunday morning", as a condition on the evening
        label = constraint_label("rostering", "museum", 3)
        score = judged("rostering", "museum", (
            label + """
    FOREACH evening IN roster[Day = sat, Part = evening]
    MUSTBE evening.Works + roster[Guard = evening.Guard, Day = sun, Part = morning].Works <= 1""",
            label + """
    FOREACH evening IN roster[Shift = SatEvening]
    MUSTBE roster[Guard = evening.Guard, Shift = SunMorning].Works = 0 WHENEVER evening.Works = 1"""))
        self.assertTrue(J.ok(score), score)

    def test_a_condition_on_the_loop_value(self):
        # call-center 1 in one block: the day of the loop in a WHENEVER
        text = (MODELS / "rostering" / "call_center.tm").read_text()
        label = constraint_label("rostering", "call_center", 1)
        old = text[text.index(label):text.index(constraint_label("rostering", "call_center", 2))]
        score = judged("rostering", "call_center", (old, label + """
    FOREACH day IN DOMAIN(roster.Day)
    MUSTBE SUM(roster[Day = day].Works) >= 3 WHENEVER day IN (Mon, Fri)
    MUSTBE SUM(roster[Day = day].Works) >= 2

"""))
        self.assertTrue(J.ok(score), score)

    def test_a_lookup_without_a_row(self):
        score = judged("rostering", "ward", ("roster[Part = night, Day < day_count]", "roster[Part = night]"))
        self.assertFalse(score["usable"])
        self.assertRegex(score["error"], r"line \d+: roster\[Nurse = night.Nurse, Day = night.Day \+ 1, Part = day\] "
                                         r"found no row for Ann, 4, day: .* a lookup used as one value needs exactly one\. ")

    def test_an_error_in_the_model(self):
        score = judged("scheduling", "chores", ("MINIMIZE chores[Chore = Cooking]", "MINIMIZE chores[Chore = Cookin]"))
        self.assertFalse(score["usable"])
        self.assertIn("did you mean Cooking?", score["error"])


@unittest.skipIf(J.missing("minizinc"), J.missing("minizinc"))
class MiniZincLanguageTest(unittest.TestCase):
    """Models written in MiniZinc, the rival language of the benchmark."""

    def solved(self, texts):
        """The exported models of some texts, solved four at a time."""
        def one(text):
            with tempfile.TemporaryDirectory() as tmp:
                path = Path(tmp) / "m.mzn"
                path.write_text(text)
                return J.export(path)
        with ThreadPoolExecutor(4) as pool:
            return list(pool.map(one, texts))

    def test_references_are_right(self):
        paths = sorted(J.MZN_MODELS.glob("*/*.mzn"))
        self.assertTrue(paths)
        for path, exported in zip(paths, self.solved([p.read_text() for p in paths])):
            self.assertTrue(J.ok(J.judge(J.problem_of(path), exported)), (path.name, exported))

    def test_every_example_of_the_guide_has_a_plan(self):
        # a block with its own data and a solve item is a whole model; the others add to the first
        # example's data, or, on trucks, to that of the last example with a fee
        blocks = re.findall(r"^```\n(.*?)^```", RN.LANGUAGES["minizinc"][1].read_text(), re.S | re.M)
        kiosk = blocks[0].split("% Every shift needs someone.")[0]
        fees = next(b for b in reversed(blocks) if ": fee =" in b).split("\n\n")[0] + "\narray[TRUCK] of var 0..1: used;\n"

        def whole(b):
            goal = re.search(r"^solve ", b, re.M)
            data = "" if goal and "var " in b else fees if "TRUCK" in b and "enum " not in b else kiosk
            return data + b + ("" if goal else "solve satisfy;")
        texts = [whole(b) for b in blocks]
        self.assertGreater(len(texts), 20)
        for text, exported in zip(texts, self.solved(texts)):
            self.assertEqual((exported.get("answer") or exported).get("status"), "sat", (text, exported))

    def test_the_guides_mistakes_are_mistakes(self):
        data = ("enum PERSON = {V, W}; enum SHIFT = {A, B}; array[PERSON, SHIFT] of var 0..1: works; enum DAY = {Mon, Tue};"
                "array[DAY] of var 0..1: open; var 0..30: x; var 0..30: y; var 0..30: cost;\n")
        wrong = ["constraint forall(s in SHIFT)(sum(p in PERSON) works[p, s] >= 1)", "constraint works[V][A] = 1",
                 "constraint forall(p in PERSON) { works[p, A] = 1 }", "array[1..2, 1..2] of int: m = [[1, 2], [3, 4]]",
                 "constraint if x > 3 then y = 1", "constraint max(x, y, 3) = 3", "constraint 10 <= x <= 20",
                 "constraint forall(d in DAY where d != Tue)(open[d + 1] = 1)", "constraint minimize cost", "solve minimize x", "int: V = 1",
                 "int: n", "array[0..1] of int: a = [1, 2]", "constraint all_different([x, y])"]
        for text, exported in zip(wrong, self.solved([f"{data}{w};\nsolve satisfy;" for w in wrong])):
            self.assertEqual(exported["status"], "error", text)

    def test_answers_and_errors(self):
        texts = ["var 0..5: x;\nconstraint y > 2;\nsolve satisfy;",
                 "var 0..5: x; constraint x > 7; % solve maximize x\nsolve minimize x;",
                 "var int: x; solve maximize x;",
                 "var 0.0..5.0: x; constraint x >= 2.25; solve minimize 2 * x;",
                 'var 1..5: x; solve minimize x; output ["best \\(x)"];']
        undefined, none, unbounded, fraction, whole = self.solved(texts)
        self.assertEqual(undefined["status"], "error")
        self.assertIn("line 2: type error: undefined identifier `y'", RN.feedback(None, undefined))
        self.assertEqual((none["objective"], none["answer"]["status"]), ({"sense": "min"}, "unsat"))
        self.assertEqual(unbounded["answer"]["status"], "unbounded")
        self.assertAlmostEqual(fraction["answer"]["objective"], 4.5)
        self.assertEqual(whole["answer"], {"status": "sat", "objective": 1})

    def test_a_run_in_minizinc(self):
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / "run"
            RN.main(["--language", "minizinc", "--models", "reference", "--domains", "facility", "scheduling",
                     "--problems", "optmath-155064", "release-tight", "--out", str(out)])
            [record] = RN.read_results(out)             # our own problems are left out
            self.assertTrue(RN.correct(record), record)
            self.assertIn("language minizinc; task full", (out / "config.txt").read_text())
        for wrong in (["--solver", "clpfd"], ["--task", "constraints"]):
            with self.assertRaises(SystemExit), redirect_stderr(StringIO()):
                RN.main(["--language", "minizinc", *wrong])

    def test_the_prompts_differ_only_in_the_language(self):
        problem = G.load("facility", "optmath-155064")
        for language, name, other in (("tablemate", "tablemate", "MiniZinc"), ("minizinc", "MiniZinc", "tablemate")):
            text = RN.prompt(problem, "full", language)
            self.assertTrue(text.startswith(f"Write the request as a model in {name}. This is its language:"))
            self.assertIn(problem.text(), text)
            self.assertNotIn(other, text)


class MeaningTest(unittest.TestCase):
    """The meaning judge, on the new domains' references and mutations of them."""

    def test_a_requirement_left_out(self):
        score = judged("assignment", "translators", ("Document = Contract].Takes = 0", "Document = Contract].Takes >= 0"))
        self.assertFalse(J.ok(score))
        self.assertEqual(score["requirements_wrong"], [3])

    def test_inventory_decodes_decision_table_and_numeric_days(self):
        rows = [M.Row([n], [("Baked", n)], "production", {"Day": n}) for n in range(1, 5)]
        rows += [M.Row([n], [("Carried", 0)], "storage", {"Day": n}) for n in range(1, 5)]
        self.assertEqual(G.load("inventory", "cakes").module.decode(rows), (1, 2, 3, 4))

    def test_inventory_ignores_auxiliary_initial_period_but_rejects_ambiguous_decisions(self):
        rows = [M.Row([f"week{n}", n], [("Qty", n)], "orders", {"Week": f"week{n}", "W": n})
                for n in range(1, 5)]
        rows += [M.Row([f"week{n}", n], [("StockEnd", 0)], "inventory",
                       {"Week": f"week{n}", "W": n}) for n in range(5)]
        self.assertEqual(G.load("inventory", "paint").module.decode(rows), (1, 2, 3, 4))
        rows.append(M.Row(["week1", 1], [("Order", 1)], "other"))
        with self.assertRaisesRegex(J.Unjudgeable, "several tables"):
            G.load("inventory", "paint").module.decode(rows)

    def test_a_bound_off_by_one(self):
        score = judged("inventory", "cakes", ("max_kept = 4", "max_kept = 5"))
        self.assertFalse(J.ok(score))
        self.assertEqual(score["requirements_wrong"], [3])

    def test_a_wrong_objective(self):
        score = judged("jobshop", "workshop", ("MINIMIZE MAX(s.Start + s.Hours FOR s IN steps)",
                                               "MINIMIZE SUM(s.Start + s.Hours FOR s IN steps)"))
        self.assertTrue(score["answer_ok"] is False or not score["model_ok"])
        self.assertFalse(J.ok(score))

    def test_a_constant_objective(self):
        score = judged("jobshop", "workshop", ("MINIMIZE MAX(s.Start + s.Hours FOR s IN steps)",
                                               "MINIMIZE SUM(s.Hours FOR s IN steps)"))
        self.assertFalse(J.ok(score))

    def test_rewritings_pass(self):
        for old, new in [
                ("MINIMIZE COUNT(COUNT(boxes[Van = v]) > 0 FOR v IN Vans)",
                 "MINIMIZE COUNT(SUM(boxes[Van = v].Kg) > 0 FOR v IN DOMAIN(boxes.Van))"),
                ("MINIMIZE COUNT(COUNT(boxes[Van = v]) > 0 FOR v IN Vans)",
                 "MINIMIZE SUM((SUM(boxes[Van = v].Kg) > 0) FOR v IN DOMAIN(boxes.Van))"),
                ("MINIMIZE COUNT(COUNT(boxes[Van = v]) > 0 FOR v IN Vans)",
                 "LOCAL used = COUNT(COUNT(boxes[Van = v]) > 0 FOR v IN DOMAIN(boxes.Van))\n    MINIMIZE used"),
                ("FOREACH van IN Vans\n    MUSTBE SUM(boxes[Van = van].Kg) <= max_kg",
                 "FOREACH van IN (Van1, Van2, Van3)\n    MUSTBE SUM(boxes[Van = van].Kg) <= max_kg")]:
            score = judged("packing", "vans", (old, new))
            self.assertTrue(J.ok(score), (new, score))

    def test_several_tables_and_chosen_names(self):
        score = judged("packing", "vans", ("MUSTBE boxes[Box = Tools].Van = Van1", "MUSTBE boxes[Box = Tools].Van = Van2"))
        self.assertFalse(J.ok(score))
        self.assertEqual(score["requirements_wrong"], [4])
        score = judged("facility", "warehouses", ("MUSTBE link.Supplies <= sites[Site = link.Site].Open", "MUSTBE link.Supplies >= 0"))
        self.assertFalse(J.ok(score))
        self.assertIn(2, score["requirements_wrong"])     # and 4: without the link, open sites don't matter


class NamesTest(unittest.TestCase):
    def test_each_table_has_its_own_names(self):
        from .meaning import rows_of
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "m.tm"
            path.write_text("TABLE jobs\n    KNOWN Job IN (J0, J1)\n    UNKNOWN Day IN (Mon, Tue)\n"
                            "TABLE extra\n    KNOWN Spot IN 1..1\n    UNKNOWN Day IN (Sat, Sun)\n"
                            'CONSTRAINT a\n    MUSTBE extra[Spot = 1].Day = Sun\n')
            exported = J.export(path)
        self.assertEqual(exported["names"], {"jobs": {"Day": ["Mon", "Tue"]}, "extra": {"Day": ["Sat", "Sun"]}})
        rows = rows_of(exported, {"r0": 1, "r1": 2, "r2": 2})
        self.assertEqual([r.cells for r in rows], [[("Day", "mon")], [("Day", "tue")], [("Day", "sun")]])


class VerdictTest(unittest.TestCase):
    """bench/verdict.py: the plan a model found, against gold, whatever the table's shape."""

    def plan(self, rows, columns=("Chore", "Day"), unknown=("Day",)):
        return {"status": "sat", "objective": None,
                "tables": [{"name": None, "columns": list(columns), "unknown": list(unknown), "rows": rows}]}

    def test_a_plan_by_task_and_by_task_and_day(self):
        from .verdict import verdict
        right = [["Laundry", 1], ["Dishes", 2], ["Shopping", 1], ["Cooking", 2]]
        self.assertEqual(verdict("scheduling", "chores", self.plan(right))["note"],
                         "The plan meets every requirement and is the best one.")
        days = {"Laundry": 1, "Dishes": 2, "Shopping": 2, "Cooking": 2}     # shopping and cooking the same day
        pairs = [[c, d, int(days[c] == d)] for c in days for d in (1, 2, 3)]
        v = verdict("scheduling", "chores", self.plan(pairs, ("Task", "Day", "Assigned"), ("Assigned",)))
        self.assertFalse(v["right"])
        self.assertEqual([b["number"] for b in v["broken"]], [2, 3])

    def test_a_task_with_two_days_is_unreadable(self):
        from .verdict import verdict
        pairs = [[c, d, 1] for c in ("Laundry", "Dishes", "Shopping", "Cooking") for d in (1, 2)]
        v = verdict("scheduling", "chores", self.plan(pairs, ("Task", "Day", "Assigned"), ("Assigned",)))
        self.assertEqual(v["status"], "unreadable")
        self.assertIn("each task needs exactly one", v["note"])

    def test_a_shift_split_into_day_and_part(self):
        from .verdict import verdict
        parts = ("Morning", "Afternoon", "Evening")
        works = {("Kai", "Sat", "Evening")}
        rows = [[p, d, t, int((p, d, t) in works)] for p in ("Gil", "Hal", "Ivy", "Jo", "Kai", "Lou")
                for d in ("Sat", "Sun") for t in parts]
        v = verdict("rostering", "museum-six", self.plan(rows, ("Person", "Day", "Part", "Works"), ("Works",)))
        self.assertNotEqual(v.get("status"), "unreadable")
        self.assertFalse(v["right"])
        missing = verdict("rostering", "museum-six",
                          self.plan([r[:2] + r[3:] for r in rows], ("Person", "Day", "Works"), ("Works",)))
        self.assertIn("names a person but no shift", missing["note"])

    def test_a_route_by_position_with_chosen_places(self):
        from .verdict import verdict
        def plan(order):
            return {"status": "sat", "objective": None, "tables": [
                {"name": "route", "columns": ["Pos", "Order"], "unknown": ["Order"],
                 "rows": [[i + 1, p] for i, p in enumerate(order)]},
                {"name": "dist", "columns": ["From", "To", "Km"], "unknown": [],
                 "rows": [["Depot", "Butcher", 4]]}]}
        best = ["Depot", "Florist", "Butcher", "Grocer", "Chemist", "Tailor", "Depot"]
        self.assertTrue(verdict("routing", "courier", plan(best))["optimal"])
        chemist_first = ["Depot", "Florist", "Chemist", "Grocer", "Butcher", "Tailor", "Depot"]
        self.assertFalse(verdict("routing", "courier", plan(chemist_first))["right"])
        # legs as a helper table with a chosen column: without the ANSWER they are taken for the
        # route (and judged wrong); with it, the plan is read from the route's table
        helped = plan(best)
        helped["tables"][1].update(columns=["From", "To", "Km", "Used"], unknown=["Used"], rows=[["Depot", "Florist", 3, 1]])
        self.assertIsNot(verdict("routing", "courier", helped).get("right"), True)
        helped["answer_tables"] = ["route"]
        self.assertTrue(verdict("routing", "courier", helped)["optimal"])


if __name__ == "__main__":
    unittest.main()
