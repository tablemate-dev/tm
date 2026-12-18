"""The web server: .venv/bin/python -m unittest web.test_server"""
import json
import tempfile
import threading
import unittest
import urllib.error
import urllib.request
from http.server import ThreadingHTTPServer
from pathlib import Path

from . import server as S


class ServerTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        S.Handler.threads = S.Threads(Path(cls.tmp.name))
        cls.httpd = ThreadingHTTPServer(("127.0.0.1", 0), S.Handler)
        cls.url = f"http://127.0.0.1:{cls.httpd.server_address[1]}"
        threading.Thread(target=cls.httpd.serve_forever, daemon=True).start()

    @classmethod
    def tearDownClass(cls):
        cls.httpd.shutdown()
        cls.tmp.cleanup()

    def call(self, method, path, body=None):
        data = json.dumps(body).encode() if body is not None else None
        req = urllib.request.Request(self.url + path, data=data, method=method,
                                     headers={"Content-Type": "application/json"})
        try:
            with urllib.request.urlopen(req) as resp:
                return resp.status, json.load(resp)
        except urllib.error.HTTPError as e:
            return e.code, json.load(e)

    def test_threads_are_saved_found_and_deleted(self):
        self.assertEqual(self.call("PUT", "/api/threads/a1", {"title": "Vans", "updated": "2",
                                                               "messages": [{"role": "user", "content": "six boxes"}]})[0], 200)
        self.call("PUT", "/api/threads/b2", {"title": "Clinics", "updated": "3", "messages": []})
        self.assertEqual([t["id"] for t in self.call("GET", "/api/threads")[1]], ["b2", "a1"])
        self.assertEqual([t["id"] for t in self.call("GET", "/api/threads?q=SIX+boxes")[1]], ["a1"])
        self.call("DELETE", "/api/threads/a1")
        self.assertEqual(self.call("GET", "/api/threads/a1")[0], 404)

    def test_thread_ids_cannot_leave_the_folder(self):
        self.assertEqual(self.call("PUT", "/api/threads/..%2Fx", {})[0], 400)
        self.assertEqual(self.call("GET", "/../server.py")[0], 404)

    def test_an_example_is_its_reference_model_or_its_request_as_comments(self):
        examples = {(e["domain"], e["id"]): e for e in self.call("GET", "/api/config")[1]["examples"]}
        self.assertEqual(examples["scheduling", "chores"]["model"], (S.ROOT / "models" / "scheduling" / "chores.tm").read_text())
        self.assertTrue(examples["rostering", "library"]["reference"])            # models/rostering/library_desk.tm
        bare = examples["scheduling", "csplib-balanced-academic-curriculum-problem"]
        self.assertFalse(bare["reference"])
        self.assertTrue(all(line == "#" or line.startswith("# ") for line in bare["model"].strip().split("\n")))

    def test_config_carries_the_version(self):
        self.assertEqual(self.call("GET", "/api/config")[1]["version"], (S.ROOT / "VERSION").read_text().split()[0])

    def test_judge_takes_example_problems_only(self):
        self.assertEqual(self.call("POST", "/api/judge", {"model": "", "domain": "..", "id": "x"})[1]["status"], "none")
        self.assertIn("restart the server", self.call("POST", "/api/judge", {"domain": "scheduling", "id": "chores"})[1]["error"])
        model = (S.ROOT / "models" / "scheduling" / "chores.tm").read_text()
        answer = self.call("POST", "/api/solve", {"model": model})[1]["answer"]
        result = self.call("POST", "/api/judge", {"answer": answer, "domain": "scheduling", "id": "chores"})[1]
        self.assertTrue(result["right"] and result["optimal"])

    def test_solve_returns_the_plan(self):
        model = 'TABLE t\n  KNOWN A IN (x, y)\n  UNKNOWN B IN 1..2\nCONSTRAINT "x first"\n' \
                '  MUSTBE t[A = x].B = 1\n'
        status, result = self.call("POST", "/api/solve", {"model": model})
        self.assertEqual(result["answer"]["status"], "sat")
        self.assertIn(["x", 1], result["answer"]["tables"][0]["rows"])
        status, result = self.call("POST", "/api/check", {"model": "TABLE t\n  KNOWN A IN (x)\n  UNKNOWN B\n"})
        self.assertEqual((result["status"], result["line"]), ("error", 3))

    def test_a_model_is_tested_for_what_its_constraints_rule_out(self):
        table = 'TABLE t\n  KNOWN A IN (x, y)\n  UNKNOWN B IN 1..2\n'
        def test(block, label):
            return self.call("POST", "/api/test", {"model": table + block, "labels": [label]})[1]
        self.assertTrue(test('CONSTRAINT "x first"\n  MUSTBE t[A = x].B = 1\n', "x first")["rules_out"])
        self.assertFalse(test('CONSTRAINT "x early"\n  MUSTBE t[A = x].B <= 2\n', "x early")["rules_out"])
        none = test('CONSTRAINT "x late"\n  MUSTBE t[A = x].B = 3\n', "x late")
        self.assertEqual((none["answer"]["status"], none["answer"]["conflict"]), ("unsat", ["x late"]))
        error = test('CONSTRAINT "z"\n  MUSTBE u.B = 1\n', "z")
        self.assertEqual((error["status"], error["line"]), ("error", 5))


if __name__ == "__main__":
    unittest.main()
