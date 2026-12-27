"""Every pair of examples in docs/mzn_tm_comparison.md means the same in both languages.

    .venv/bin/python -m unittest bench.test_comparison

A whole model must have the same optimum as its other half. A pair that adds to a model before it is run with
that model's data: with its own goal if it has one, and otherwise with a few random ones, so that it is not
enough for both to have a plan.
"""
import random
import re
import tempfile
import unittest
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from . import judge as J

PAGE = (J.ROOT / "docs" / "mzn_tm_comparison.md").read_text()
BLOCKS = re.findall(r"^```(\w+)\n(.*?)^```", PAGE, re.S | re.M)
PEOPLE, SHIFTS = ("Vera", "Wyn", "Zed"), ("MonAM", "MonPM", "TueAM", "TuePM")


def solved(models):
    """The answers of [(language, text)], four at a time."""
    def one(model):
        language, text = model
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / f"m.{'mzn' if language == 'minizinc' else 'tm'}"
            path.write_text(text)
            exported = J.export(path, solver="minizinc")
        return exported.get("answer") or exported
    with ThreadPoolExecutor(4) as pool:
        return list(pool.map(one, models))


def random_goal(seed):
    """The same goal in both languages: a weight for each person and shift of the kiosk."""
    rng = random.Random(seed)
    w = [[rng.randint(-9, 9) for _ in SHIFTS] for _ in PEOPLE]
    mzn = (f"array[PERSON, SHIFT] of int: weight = [| {' | '.join(', '.join(map(str, r)) for r in w)} |];\n"
           "solve maximize sum(p in PERSON, s in SHIFT)(weight[p, s] * works[p, s]);\n")
    tm = (f"TABLE weights\n    KNOWN (Person IN ({', '.join(PEOPLE)}), Shift IN ({', '.join(SHIFTS)}), Weight) IN "
          f"({', '.join('(' + ', '.join(map(str, r)) + ')' for r in w)})\n",
          'OBJECTIVE "random"\n    MAXIMIZE SUM(weights[Person = r.Person, Shift = r.Shift].Weight * r.Works FOR r IN rota)\n')
    return mzn, tm


def pairs():
    """[(title, MiniZinc model, tablemate model)]"""
    out, data = [], None
    for (_, mzn), (_, tm) in zip(BLOCKS[::2], BLOCKS[1::2]):
        title = re.search(r'"([^"]+)"', tm)[1]
        if "ANSWER" in tm:                                              # a whole model; the next ones may add to it
            data = re.split(r"^% [^\n]*\nconstraint", mzn, maxsplit=1, flags=re.M)[0], re.split(r"^CONSTRAINT", tm, maxsplit=1, flags=re.M)[0]
            out.append((title, mzn, tm))
        elif "OBJECTIVE" in tm:
            out.append((title, data[0] + mzn, data[1] + tm))
        else:
            for seed in range(4):
                goal, (weights, objective) = random_goal(seed)
                out.append((f"{title} (goal {seed})", data[0] + mzn + goal, data[1] + weights + tm + objective))
    return out


@unittest.skipIf(J.missing("minizinc"), J.missing("minizinc"))
class ComparisonTest(unittest.TestCase):

    def test_the_two_languages_alternate(self):
        self.assertGreater(len(BLOCKS), 40)
        self.assertEqual([language for language, _ in BLOCKS], ["minizinc", "tablemate"] * (len(BLOCKS) // 2))

    def test_both_state_the_same_requirements(self):
        # each text in quotes is a comment of the MiniZinc block (one that needs a word more there, or less, is listed)
        for (_, mzn), (_, tm) in zip(BLOCKS[::2], BLOCKS[1::2]):
            comments = set(re.findall(r"^% (.*)$", mzn, re.M))
            for text in re.findall(r'^(?:CONSTRAINT|OBJECTIVE) "(.*)"$', tm, re.M):
                self.assertIn(text, comments)

    def test_every_pair_means_the_same(self):
        found = pairs()
        answers = solved([m for _, mzn, tm in found for m in (("minizinc", mzn), ("tablemate", tm))])
        for (title, mzn, tm), a, b in zip(found, answers[::2], answers[1::2]):
            with self.subTest(title):
                self.assertEqual(a.get("status"), "sat", (mzn, a))
                self.assertEqual(b.get("status"), "sat", (tm, b))
                self.assertEqual(a["objective"], b["objective"], (mzn, tm))

    def test_the_mistakes_are_mistakes(self):
        mzn = ("enum PERSON = {V, W}; enum SHIFT = {A, B}; array[PERSON, SHIFT] of var 0..1: works; enum DAY = {Mon, Tue};"
               "array[DAY] of var 0..1: open; var 0..30: x; var 0..30: y;\n")
        tm = ("TABLE rota\n    KNOWN Person IN (Vera, Wyn)\n    KNOWN Shift IN (A, B)\n    UNKNOWN Works IN 0..1\n"
              "TABLE areas\n    KNOWN (Area, Sites) IN ((1, (A, B)), (2, (B)))\nANSWER rota\nCONSTRAINT \"x\"\n    ")
        wrong = [("minizinc", f"{mzn}{w};\nsolve satisfy;") for w in (
            "constraint forall(s in SHIFT)(sum(p in PERSON) works[p, s] >= 1)", "constraint works[V][A] = 1",
            "array[1..2, 1..2] of int: m = [[1, 2], [3, 4]]", "array[0..2] of int: due = [5, 7, 4]", "constraint if x > 3 then y = 1",
            "constraint max(x, y, 3) = 3", "constraint forall(d in DAY where d != Tue)(open[d + 1] = 1)", "int: V = 1")]
        wrong += [("tablemate", tm + w) for w in (
            "MUSTBE rota[Vera, A] = 1", "FOREACH r IN rota[Works = 1] MUSTBE r.Works = 1", "MUSTBE rota.Works <= 0",
            "FOREACH r IN rota MUSTBE r.Works = 1 -> r.Works = 0", "MUSTBE SUM(x.Works FOR x IN rota WHERE x.Shift = A) = 1",
            "MUSTBE COUNT(areas[Sites = A]) <= COUNT(rota[Works = 1])", "FOREACH r IN rota IF r.Works = 1 THEN MUSTBE r.Works = 1")]
        for (language, text), answer in zip(wrong, solved(wrong)):
            self.assertEqual(answer.get("status"), "error", (language, text, answer))
