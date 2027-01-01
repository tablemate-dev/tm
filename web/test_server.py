"""The web server: .venv/bin/python -m unittest web.test_server"""
import http.client
import json
import subprocess
import tempfile
import threading
import time
import unittest
import unittest.mock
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
        bare = next(e for e in examples.values() if not e["reference"])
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

    def test_a_model_cannot_read_files(self):
        with tempfile.NamedTemporaryFile("w", suffix=".csv") as f:
            f.write("A\nsecret\n")
            f.flush()
            _, result = self.call("POST", "/api/check", {"model": f'TABLE t\n  KNOWN A IN FILE("{f.name}")\n  UNKNOWN B IN 0..1\n'})
        self.assertEqual((result["status"], result["line"]), ("error", 2))
        self.assertIn("the playground can't read files", result["error"])

    def test_solve_returns_the_plan(self):
        model = 'TABLE t\n  KNOWN A IN (x, y)\n  UNKNOWN B IN 1..2\nCONSTRAINT x_first\n' \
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
        self.assertTrue(test('CONSTRAINT x_first\n  MUSTBE t[A = x].B = 1\n', "x_first")["rules_out"])
        self.assertFalse(test('CONSTRAINT x_early\n  MUSTBE t[A = x].B <= 2\n', "x_early")["rules_out"])
        none = test('CONSTRAINT x_late\n  MUSTBE t[A = x].B = 3\n', "x_late")
        self.assertEqual((none["answer"]["status"], none["answer"]["conflict"]), ("unsat", ["x_late"]))
        error = test('CONSTRAINT z\n  MUSTBE u.B = 1\n', "z")
        self.assertEqual((error["status"], error["line"]), ("error", 5))

    def test_a_global_is_looked_at(self):
        model = 'TABLE t\n  KNOWN A IN (x, y)\n  UNKNOWN B IN 1..2\nCONSTRAINT x_first\n  MUSTBE t[A = x].B = 1\nGLOBAL temp = SUM(t.B)\n'
        view = self.call("POST", "/api/test", {"model": model, "labels": [], "view": "temp"})[1]["view"]
        self.assertEqual((view["kind"], view["possible"], view["above"]), ("value", "2..3", ["x_first"]))
        # nothing is solved: it doesn't wait for the plan
        endless = S.run_service("view", self.ENDLESS + "GLOBAL temp = t[A = 1]\n", 10, "temp")
        self.assertEqual(endless["view"]["possible"], [{"cells": ["1", "1..11"], "in": "yes"}])

    def test_a_model_goes_to_minizinc_and_its_plan_comes_back(self):
        model = 'TABLE t\n  KNOWN A IN (x, y)\n  UNKNOWN B IN 1..3\nCONSTRAINT sum\n  MUSTBE SUM(t.B) = 3\n' \
                'OBJECTIVE x_low\n  MINIMIZE t[A = x].B\n'
        sent = self.call("POST", "/api/minizinc", {"model": model, "keep": None, "goal": True})[1]
        self.assertIn("solve minimize goal;", sent["minizinc"])
        self.assertIn("solve satisfy;", self.call("POST", "/api/minizinc", {"model": model, "keep": [0], "goal": False})[1]["minizinc"])
        answer = self.call("POST", "/api/minizinc-answer", {"model": model, "found": {"values": [1, 2]}})[1]["answer"]
        self.assertEqual((answer["status"], answer["objective"], answer["tables"][0]["rows"]), ("sat", 1, [["x", 1], ["y", 2]]))
        self.assertEqual(self.call("POST", "/api/minizinc-answer", {"model": model, "found": {"values": [1, 1]}})[1]["status"], "error")

    def test_another_plan_as_good(self):
        model = 'TABLE t\n  KNOWN A IN (x, y)\n  UNKNOWN B IN 1..3\nCONSTRAINT sum\n  MUSTBE SUM(t.B) = 4\n'
        plans = [self.call("POST", "/api/solve", {"model": model})[1]["answer"]["values"]]
        for _ in range(2):
            plans.append(self.call("POST", "/api/another", {"model": model, "wanted": {"best": [], "plans": plans}})[1]["answer"]["values"])
        self.assertEqual(sorted(plans), [[1, 3], [2, 2], [3, 1]])
        wanted = {"best": [], "plans": plans}
        self.assertEqual(self.call("POST", "/api/another", {"model": model, "wanted": wanted})[1]["answer"]["status"], "none")
        self.assertIn("minizinc", self.call("POST", "/api/minizinc", {"model": model, "keep": None, "goal": wanted})[1])

    def test_the_minizinc_package_is_served_if_installed(self):
        with tempfile.TemporaryDirectory() as tmp, unittest.mock.patch.object(S, "MINIZINC", Path(tmp).resolve()):
            self.assertIsNone(S.minizinc_version(S.MINIZINC))
            (S.MINIZINC / "dist").mkdir()
            (S.MINIZINC / "package.json").write_text('{"version": "9.9.9"}')
            (S.MINIZINC / "dist" / "minizinc.wasm").write_bytes(b"wasm")
            self.assertEqual(S.minizinc_version(S.MINIZINC), "9.9.9")
            with urllib.request.urlopen(self.url + "/minizinc/minizinc.wasm") as response:
                self.assertEqual((response.headers["Content-Type"], response.read()), ("application/wasm", b"wasm"))
            self.assertEqual(self.call("GET", "/minizinc/../package.json")[0], 404)

    # 12 rows with different values among 11: no plan, but it takes CLP(FD) far too long to say so.
    ENDLESS = 'TABLE t\n  KNOWN A IN 1..12\n  UNKNOWN B IN 1..11\nCONSTRAINT different\n  FOREACH x IN t, y IN t[A > x.A]\n  MUSTBE x.B <> y.B\nOBJECTIVE low\n  MINIMIZE SUM(t.B)\n'
    # Plans are found at once, but not the best one (a knapsack of 40 things).
    LONG = 'TABLE t\n  KNOWN (A, W, V) IN (' + ", ".join(f"({i}, {37 + i * 17 % 41}, {40 + i * 23 % 43})" for i in range(1, 41)) + \
           ')\n  UNKNOWN B IN 0..1\nCONSTRAINT weight\n  MUSTBE SUM(t.W * t.B) <= 900\nOBJECTIVE value\n  MAXIMIZE SUM(t.V * t.B)\n'

    def test_the_time_limit_holds_with_an_objective(self):
        """labeling/2 swallows call_with_time_limit/2's exception: no endless search for a conflict,
        and no plan passed off as the best one."""
        for model in (self.ENDLESS, self.LONG):
            start = time.monotonic()
            result = S.run_service("solve", model, 2)
            self.assertEqual((result["status"], result["answer"]), ("ok", {"status": "timeout", "unlimited": []}))
            self.assertLess(time.monotonic() - start, 8)
        result = S.run_service("test", self.ENDLESS, 2, ["different"])
        self.assertEqual((result["answer"], result["rules_out"]), ({"status": "timeout", "unlimited": []}, None))

    def test_a_dropped_request_stops_its_solver(self):
        started = []
        popen = subprocess.Popen
        def spy(*args, **kwargs):
            started.append(popen(*args, **kwargs))
            return started[-1]
        with unittest.mock.patch.object(S.subprocess, "Popen", spy):
            for path in ("/api/solve", "/api/test"):
                started.clear()
                connection = http.client.HTTPConnection("127.0.0.1", self.httpd.server_address[1])
                connection.request("POST", path, json.dumps({"model": self.ENDLESS, "labels": ["different"]}))
                while not started:
                    time.sleep(0.05)
                time.sleep(0.5)
                self.assertIsNone(started[0].poll())            # solving, while the page waits
                connection.close()
                self.assertLess(started[0].wait(timeout=5), 0)     # killed


if __name__ == "__main__":
    unittest.main()
