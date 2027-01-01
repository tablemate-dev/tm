"""The grammar for constrained decoding must accept every model that we have, and stop at the slips that LLMs make.

    .venv/bin/python -m unittest bench.test_grammar
"""
import io
import json
import unittest
from unittest.mock import patch

from . import grammar as Grammar
from . import judge as J
from . import llm as LLM

READER = Grammar.Reader(Grammar.grammar())
MODEL = """TABLE rota
    KNOWN   Person IN (Vera, Wyn)
    KNOWN   (Shift, Day) IN ((MonAM, 1), (TueAM, 2))
    UNKNOWN Works IN 0..1

ANSWER rota

CONSTRAINT Every_shift_needs_someone
    FOREACH s IN DOMAIN(rota.Shift)
    MUSTBE COUNT(rota[Shift = s, Works = 1]) >= 1
"""


class TestGrammar(unittest.TestCase):
    def test_every_model_is_accepted(self):
        paths = sorted(J.MODELS.rglob("*.tm"))
        self.assertGreater(len(paths), 50)
        for path in paths:
            with self.subTest(path.name):
                self.assertIsNone(READER.accepts(Grammar.reply(path.read_text())))

    def test_data_may_start_on_the_next_line(self):
        for column in ["KNOWN A IN{}1..2", "KNOWN A IN{}(1, 2)", "KNOWN (A, B) IN{}((1, 2), (2, 3))", "KNOWN (A, B) IN{}Data",
                       "KNOWN (A, B) IN{}MAP(1..2, (1, 2))",
                       "KNOWN (A, B, C) IN{0}MAP(1..2, (x, y),{0}((1, 2), (2, 3)))", "KNOWN (A, B) IN{}MAP(1..2, Data)",
                       "KNOWN A IN 1..2\n    UNKNOWN B IN{}0..1"]:
            for gap in [" ", "\n        ", " \n        ", "  # the data\n        "]:
                with self.subTest(column=column, gap=gap):
                    model = f"GLOBAL Data ={gap}((1, 2), (2, 3))\n\nTABLE t\n    {column.format(gap)}\n    UNKNOWN X IN 0..1\n"
                    self.assertIsNone(READER.accepts(Grammar.reply(model)))

    def test_slips_are_stopped_where_they_are(self):
        self.assertIsNone(READER.accepts(Grammar.reply(MODEL)))
        for old, new, at in [("IN 0..1", "IN 0..1, 2", ", 2"), (">= 1", ">= 1 = 2", "= 2"),
                             ("KNOWN   Person", "known   Person", "known"), ("(TueAM, 2)", "(TueAM)", ")"),
                             ("rota[Shift = s, Works = 1]", "rota[s]", "]"), ("(Vera, Wyn)", "(1..3)", "..3"),
                             ("(Vera, Wyn)", "", "(Shift"),      # the data may be on the next line, but KNOWN is none
                             ("    MUSTBE", "    IF s = MonAM\n    MUSTBE", "IF s")]:
            with self.subTest(new):
                self.assertIn(old, MODEL)
                text = Grammar.reply(MODEL.replace(old, new, 1))
                stop = READER.accepts(text)
                self.assertIsNotNone(stop)
                self.assertIn(at, text[stop - 1:stop + len(at) + 5])

    def test_a_constraint_has_a_name_and_statements(self):
        named = MODEL + "\nOBJECTIVE fewest\n    MINIMIZE COUNT(rota[Works = 1])\n"
        self.assertIsNone(READER.accepts(Grammar.reply(named)))
        for name in ("every shift", '"Every shift."', "every_shift\n\nCONSTRAINT staffed"):
            with self.subTest(name):
                self.assertIsNotNone(READER.accepts(Grammar.reply(named.replace("Every_shift_needs_someone", name))))

    def test_a_tables_data_may_have_a_name(self):
        for header, data in [("(Shift, Day)", "((MonAM, 1), (TueAM, 2))"), ("(Shift, Day)", 'FILE("shifts.csv")'), ("(Shift, Day)", "((MonAM, (1, 2)))"),
                             ("(Shift, Day, Pay)", "MAP((MonAM, TueAM), 1..2, ((5, _), (6, 7)))")]:
            with self.subTest(data):
                text = f"GLOBAL Shifts = {data}\n\n" + MODEL.replace("(Shift, Day) IN ((MonAM, 1), (TueAM, 2))", f"{header} IN Shifts")
                self.assertIsNone(READER.accepts(Grammar.reply(text)))

    def test_what_the_translator_explains_is_let_through(self):
        for new in (">= 0.5", "% 2 = 1", "/ 2 >= 1", "// 2 >= 1", "^ 2 >= 1", ""):
            with self.subTest(new):
                self.assertIsNone(READER.accepts(Grammar.reply(MODEL.replace(">= 1", new))))

    def test_a_keyword_is_no_name_but_may_start_one(self):
        for name, ok in [("Order", True), ("INT", True), ("Mint", True), ("I", True), ("MAX", False), ("in", False), ("For", False)]:
            with self.subTest(name):
                self.assertEqual(READER.accepts(Grammar.reply(MODEL.replace("Person", name))) is None, ok)

    def test_the_server_is_asked_with_the_grammar_and_ollamas_prompt(self):
        asked = []
        answers = [{"_debug_info": {"rendered_template": "<bos>Hello"}},
                   {"parameters": "temperature    1\ntop_k    64", "modelfile": "FROM /x/sha256-abc"},
                   {"content": "```\n```", "tokens_evaluated": 5, "tokens_predicted": 2, "timings": {"prompt_ms": 10, "predicted_ms": 20}}]

        def urlopen(req, timeout):
            asked.append((req.full_url, json.loads(req.data)))
            return io.BytesIO(json.dumps(answers[len(asked) - 1]).encode())
        with patch.object(LLM.urllib.request, "urlopen", urlopen), patch.object(LLM.subprocess, "run") as ps:
            ps.return_value.stdout = "llama-server --model /y/sha256-def --port 1\nllama-server --model /x/sha256-abc --port 42\n"
            reply = LLM.Ollama("m", seed=3, think=False, grammar="root ::= \"x\"").chat([{"role": "user", "content": "Hello"}])
        self.assertEqual((reply["prompt_tokens"], reply["output_tokens"]), (5, 2))
        self.assertEqual(asked[2], ("http://127.0.0.1:42/completion", {"prompt": "Hello", "grammar": "root ::= \"x\"", "min_p": 0.0,
                                                                        "repeat_penalty": 1.0, "temperature": 1.0, "top_k": 64, "seed": 3}))


if __name__ == "__main__":
    unittest.main()
