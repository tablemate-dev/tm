"""The judge must accept the references and reject models that differ from gold in any requirement.

    .venv/bin/python -m unittest bench.test_judge
"""
import tempfile
import unittest
import json
import re
from pathlib import Path
from unittest.mock import patch

from . import judge as J
from . import gold as G
from . import meaning as M
from . import run as RN

MODELS = J.MODELS


def constraint_label(domain, pid, number):
    text = G.load(domain, pid.replace("_", "-")).text()
    match = re.search(rf"^{number}\.\s+([^\n]+)", text, re.M)
    if match is None:
        raise ValueError(f"{domain}/{pid} has no requirement {number}")
    requirement = match.group(1)
    return "CONSTRAINT " + json.dumps(requirement, ensure_ascii=False)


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

    def test_reference_is_correct(self):
        score = judged("scheduling", "chores", ("", ""))
        self.assertTrue(J.ok(score), score)

    def test_quoted_requirement_is_judged_like_its_number(self):
        label = constraint_label("scheduling", "chores", 1)
        score = judged("scheduling", "chores", (label, f"{label} part 1/1"))
        self.assertTrue(J.ok(score), score)

    def test_quoted_requirement_must_match_and_conflicts_are_mapped(self):
        problem = G.load("scheduling", "chores")
        requirement = problem.requirements[0]["text"]
        exported = {"status": "ok", "constraints": {requirement: {}},
                    "answer": {"status": "unsat", "conflict": [requirement]}}
        resolved = J.resolve_requirements(problem, exported)
        self.assertEqual(list(resolved["constraints"]), ["1"])
        self.assertEqual(resolved["answer"]["conflict"], [1])
        exported["constraints"] = {"not a requirement": {}}
        self.assertIn("matches 0 requirements", J.resolve_requirements(problem, exported)["error"])
        exported["constraints"] = {requirement: {}, requirement.upper(): {}}
        self.assertIn("different labels", J.resolve_requirements(problem, exported)["error"])

    def test_benchmark_rejects_numbered_labels_and_exports_quoted_blocks(self):
        problem = G.load("scheduling", "chores")
        text = (MODELS / "scheduling" / "chores.tm").read_text()
        label = constraint_label("scheduling", "chores", 1)
        self.assertIn("requirement text in quotes", RN.evaluate(problem, text.replace(label, "CONSTRAINT 1"))["error"])
        exported = RN.evaluate(problem, text)
        self.assertEqual(exported["status"], "ok", exported)
        self.assertIn("KNOWN", text)
        self.assertIn("UNKNOWN", text)

    def test_plan_only_judges_the_plan_whatever_the_labels(self):
        for domain, pid, edit in (("scheduling", "chores", ("<= 2", "<= 1")), ("packing", "vans", ("<= 35", "<= 20"))):
            problem = J.problem_of(MODELS / domain / f"{pid}.tm")
            text = re.sub(r'CONSTRAINT "[^"]*"', lambda m: f'CONSTRAINT "in my words {len(m.group())}"',
                          (MODELS / domain / f"{pid}.tm").read_text())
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
        score = judged("scheduling", "chores", ("KNOWN   Chore IN (Laundry, Dishes, Shopping, Cooking)",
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
        score = judged("rostering", "kitchen", ("Meal = dinner, Works = 1]) >= 3", "Meal = dinner, Works = 1]) >= 2"))
        self.assertEqual(score["requirements_ok"], 5)
        self.assertFalse(score["model_ok"])

    def test_bound_on_a_count_changes(self):
        score = judged("scheduling", "conference", ("MUSTBE COUNT(events[Session = session]) <= 2", "MUSTBE COUNT(events[Session = session]) <= 3"))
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
        score = judged("scheduling", "release_tight", ("MUSTBE m.Sprint <= 2", "MUSTBE m.Sprint <= 3"))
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
            """FOREACH first IN services[Service IN (Network, IAM)]
    FOREACH other IN services[Service NOT IN (Network, IAM)]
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
        score = judged("rostering", "ward", ("roster[Part = night, Day < 3]", "roster[Part = night]"))
        self.assertFalse(score["usable"])
        self.assertRegex(score["error"], r"line \d+: roster\[Nurse = night.Nurse, Day = night.Day \+ 1, Part = day\] "
                                         r"found no row \(for .*\); a lookup used as one value needs exactly one row")

    def test_an_error_in_the_model(self):
        score = judged("scheduling", "chores", ("MINIMIZE chores[Chore = Cooking]", "MINIMIZE chores[Chore = Cookin]"))
        self.assertFalse(score["usable"])
        self.assertIn("did you mean Cooking?", score["error"])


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
        score = judged("inventory", "cakes", ("plan[Num <= d.Num]) <= 4", "plan[Num <= d.Num]) <= 5"))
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
                ("MINIMIZE COUNT(COUNT(boxes[Van = v]) > 0 FOR v IN DOMAIN(boxes.Van))",
                 "MINIMIZE COUNT(SUM(boxes[Van = v].Kg) > 0 FOR v IN DOMAIN(boxes.Van))"),
                ("MINIMIZE COUNT(COUNT(boxes[Van = v]) > 0 FOR v IN DOMAIN(boxes.Van))",
                 "MINIMIZE SUM((SUM(boxes[Van = v].Kg) > 0) FOR v IN DOMAIN(boxes.Van))"),
                ("MINIMIZE COUNT(COUNT(boxes[Van = v]) > 0 FOR v IN DOMAIN(boxes.Van))",
                 "LOCAL used = COUNT(COUNT(boxes[Van = v]) > 0 FOR v IN DOMAIN(boxes.Van))\n    MINIMIZE used"),
                ("FOREACH van IN DOMAIN(boxes.Van)\n    MUSTBE SUM(boxes[Van = van].Kg) <= 35",
                 "FOREACH van IN (Van1, Van2, Van3)\n    MUSTBE SUM(boxes[Van = van].Kg) <= 35")]:
            score = judged("packing", "vans", (old, new))
            self.assertTrue(J.ok(score), (new, score))

    def test_several_tables_and_chosen_names(self):
        score = judged("packing", "vans", ("MUSTBE boxes[Box = Tools].Van = Van1", "MUSTBE boxes[Box = Tools].Van = Van2"))
        self.assertFalse(J.ok(score))
        self.assertEqual(score["requirements_wrong"], [4])
        score = judged("facility", "warehouses", ("MUSTBE link.Supplies <= sites[Site = link.Site].Open", "MUSTBE link.Supplies >= 0"))
        self.assertFalse(J.ok(score))
        self.assertIn(2, score["requirements_wrong"])     # and 4: without the link, open sites don't matter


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
