"""The playground's server: models written in an editor, checked and solved, with an optional
assistant (a local LLM, through Ollama).

    .venv/bin/python -m web.server [--port 8765] [--open]    (or make playground)

then open http://127.0.0.1:8765 (--open does it).

It serves web/static/, and an API that the page reaches only through web/static/api.mjs:

    GET  /api/config                    what the assistant is told of the language (bench/guide_tablemate.md), the example problems, swipl's and tablemate's versions
    GET  /api/models                    the installed Ollama models
    POST /api/chat   {model, messages}  Ollama's streamed chat (NDJSON), passed through
    POST /api/check  {model}            src/service.pl: the model translated, or its error
    POST /api/solve  {model}            the same, with its best plan or a minimal conflict
    POST /api/judge  {answer, domain, id}  the plan a model found, against its example problem's gold
    POST /api/test   {model, labels}    the model checked, solved, and whether the constraints labelled
                                        labels rule plans out (src/service.pl's test_model/3); with
                                        view, a GLOBAL's name, what it is instead (view_model/3)
                                        (a page that drops one of these requests stops its swipl)
    POST /api/another {model, wanted}   another plan as good as those of wanted, {best, plans} (another_model/3)
    POST /api/minizinc {model, keep, goal}  the model written in MiniZinc, for the page to solve (static/minizinc.mjs)
    POST /api/minizinc-answer {model, found}  the answer from what MiniZinc found: its plan is checked in Prolog
    GET  /minizinc/FILE                 the MiniZinc package, from web/node_modules, if it is installed
    GET  /api/threads[?q=text]          the saved models (summaries), newest first
    GET|PUT|DELETE /api/threads/ID      one model (request, text, runs, chat), as JSON, in web/threads/ID.json

Only the solver needs a server for long: a static build could run src/service.pl in swipl-wasm,
call Ollama directly (with OLLAMA_ORIGINS set) and keep threads in the browser.
"""
import argparse
import json
import re
import select
import socket
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.request
import webbrowser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

from bench import llm as LLM
from bench.verdict import verdict
from web.examples import examples

ROOT = Path(__file__).resolve().parent.parent
STATIC = Path(__file__).resolve().parent / "static"
THREADS = Path(__file__).resolve().parent / "threads"
SERVICE = ROOT / "src" / "service_main.pl"
MINIZINC = Path(__file__).resolve().parent / "node_modules" / "minizinc"      # npm install --prefix web
SOLVE_SECONDS = 60
THREAD_ID = re.compile(r"^[A-Za-z0-9_-]{1,64}$")
# The Python this process has loaded: when it changes on disk, the page asks for a restart
# (the Prolog runs in a fresh swipl each time, and the page's files are served fresh).
CODE = [Path(__file__).resolve(), Path(__file__).resolve().parent / "examples.py"] + sorted((ROOT / "bench").glob("*.py"))
LOADED = {p: p.stat().st_mtime for p in CODE}
TYPES = {".html": "text/html; charset=utf-8", ".css": "text/css; charset=utf-8",
         ".mjs": "text/javascript; charset=utf-8", ".js": "text/javascript; charset=utf-8", ".svg": "image/svg+xml", ".png": "image/png", ".woff2": "font/woff2",
         ".wasm": "application/wasm"}


# --- what the page calls ---------------------------------------------------------------------

def prolog_version():
    """The version of the swipl the solver runs on ("9.2.9"), or None."""
    try:
        out = subprocess.run(["swipl", "--version"], capture_output=True, text=True, timeout=10).stdout
    except (OSError, subprocess.SubprocessError):
        return None
    match = re.search(r"version (\S+)", out)
    return match.group(1) if match else None


PROLOG_VERSION = prolog_version()


def minizinc_version(package=MINIZINC):
    """The version of the MiniZinc package, or None if it isn't installed."""
    try:
        return json.loads((package / "package.json").read_text())["version"]
    except (OSError, ValueError, KeyError):
        return None


def config():
    stale = sorted(p.name for p in CODE if p.stat().st_mtime != LOADED[p])
    return {"language": (ROOT / "bench" / "guide_tablemate.md").read_text(), "examples": examples(), "stale": stale,
            "prolog": PROLOG_VERSION, "minizinc": minizinc_version(), "version": (ROOT / "VERSION").read_text().split()[0]}


def run_service(action, model, seconds=SOLVE_SECONDS, data=None, gone=lambda: False):
    """service_main.pl's answer for a model's text (check, solve, or an action that takes data, such
    as test with its labels); it can't read files of data (FILE). None, with its swipl killed, once gone() says that nobody waits for it any more."""
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp) / "model.tm"
        path.write_text(model)
        extra = [json.dumps(data)] if data is not None else []
        deadline = time.monotonic() + seconds + 10         # swipl keeps the limit itself; this is in case it can't
        with subprocess.Popen(["swipl", "-Dtablemate_files=false", str(SERVICE), action, str(path), str(seconds)] + extra,
                              stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True) as swipl:
            try:
                while True:
                    try:
                        out, err = swipl.communicate(timeout=0.2)
                        break
                    except subprocess.TimeoutExpired:
                        if gone():
                            return None
                        if time.monotonic() > deadline:
                            return {"status": "error", "error": "the solver did not stop", "line": None}
            finally:
                if swipl.poll() is None:
                    swipl.kill()
    try:
        return json.loads(out.strip().splitlines()[-1])
    except (IndexError, json.JSONDecodeError):
        return {"status": "error", "error": (err or out or "no output").strip()[-2000:], "line": None}


def test_model(request, gone=lambda: False):
    """src/service.pl's test_model/3: the model checked and solved, and whether the constraints
    labelled labels rule out any plan the other blocks allow (shaped by static/testing.mjs); or, with
    view, view_model/3: what the GLOBAL of that name is."""
    if request.get("view"):
        return run_service("view", request.get("model", ""), 30, str(request["view"]), gone)
    labels = [str(label) for label in request.get("labels") or []]
    return run_service("test", request.get("model", ""), 30, labels, gone)


_capabilities = {}


def judge(request):
    """The plan a model found (service.pl's answer), against its example problem's gold."""
    domain, pid = request.get("domain", ""), request.get("id", "")
    if not (ROOT / "problems" / domain / f"{pid}.txt").is_file() or "/" in domain + pid or ".." in domain + pid:
        return {"status": "none", "error": "not an example problem"}
    if not isinstance(request.get("answer"), dict):
        return {"status": "error", "error": "no plan to check (the page and the server don't match: restart the server)"}
    try:
        return verdict(domain, pid, request.get("answer"))
    except Exception as e:                          # a judge failure must not break the page
        return {"status": "error", "error": f"the judge failed: {e}"}


def chat_body(model, messages):
    """Ollama's /api/chat request: thinking off where the model has it (as in the benchmark)."""
    if model not in _capabilities:
        try:
            with _post(f"{LLM.HOST}/api/show", {"model": model}) as show:
                _capabilities[model] = json.load(show).get("capabilities", [])
        except (urllib.error.URLError, OSError):
            return {"model": model, "messages": messages, "stream": True, "options": {"num_ctx": LLM.NUM_CTX}}
    body = {"model": model, "messages": messages, "stream": True, "options": {"num_ctx": LLM.NUM_CTX}}
    if "thinking" in _capabilities[model]:
        body["think"] = LLM.traits(model).get("think", False)
    return body


def _post(url, data, timeout=30):
    req = urllib.request.Request(url, data=json.dumps(data).encode(), headers={"Content-Type": "application/json"})
    return urllib.request.urlopen(req, timeout=timeout)


class Threads:
    """Threads as JSON files, one per thread, named by its id."""

    def __init__(self, folder=THREADS):
        self.folder = folder

    def path(self, tid):
        if not THREAD_ID.match(tid or ""):
            raise ValueError("bad thread id")
        return self.folder / f"{tid}.json"

    def get(self, tid):
        path = self.path(tid)
        return json.loads(path.read_text()) if path.exists() else None

    def put(self, tid, thread):
        path = self.path(tid)
        self.folder.mkdir(parents=True, exist_ok=True)
        thread["id"] = tid
        tmp = path.with_suffix(".tmp")
        tmp.write_text(json.dumps(thread, indent=1, ensure_ascii=False))
        tmp.replace(path)

    def delete(self, tid):
        self.path(tid).unlink(missing_ok=True)

    def list(self, query=""):
        q = query.strip().lower()
        out = []
        for path in sorted(self.folder.glob("*.json")) if self.folder.exists() else []:
            try:
                thread = json.loads(path.read_text())
            except json.JSONDecodeError:
                continue
            texts = [thread.get(k) or "" for k in ("title", "request", "draft")] + \
                [m.get("content") or "" for m in thread.get("messages", [])]
            if q and not any(q in t.lower() for t in texts):
                continue
            out.append({k: thread.get(k) for k in ("id", "title", "pinned", "created", "updated")})
        return sorted(out, key=lambda t: t.get("updated") or "", reverse=True)


# --- HTTP ------------------------------------------------------------------------------------

class Handler(BaseHTTPRequestHandler):
    threads = Threads()

    def log_message(self, format, *args):
        pass

    def send_json(self, data, status=200):
        body = json.dumps(data, ensure_ascii=False).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def read_json(self):
        length = int(self.headers.get("Content-Length") or 0)
        return json.loads(self.rfile.read(length) or b"{}")

    def gone(self):
        """Whether the page has closed the connection (it aborts a request to stop it)."""
        try:
            return bool(select.select([self.connection], [], [], 0)[0]) and not self.connection.recv(1, socket.MSG_PEEK)
        except OSError:
            return True

    def send_result(self, result):
        """run_service's answer, unless the page is gone (None)."""
        if result is None:
            self.close_connection = True
        else:
            self.send_json(result)

    def do_GET(self):
        url = urlsplit(self.path)
        if url.path == "/api/config":
            return self.send_json(config())
        if url.path == "/api/models":
            names = LLM.installed()
            return self.send_json({"models": sorted(names)} if names is not None
                                  else {"models": [], "error": f"Ollama is not running at {LLM.HOST}"})
        if url.path == "/api/threads":
            return self.send_json(self.threads.list(parse_qs(url.query).get("q", [""])[0]))
        if url.path.startswith("/api/threads/"):
            return self.thread("GET", url.path.rsplit("/", 1)[1])
        return self.static(url.path)

    def do_PUT(self):
        return self.thread_or_404("PUT")

    def do_DELETE(self):
        return self.thread_or_404("DELETE")

    def do_POST(self):
        path = urlsplit(self.path).path
        if path in ("/api/check", "/api/solve"):
            return self.send_result(run_service(path.rsplit("/", 1)[1], self.read_json().get("model", ""), gone=self.gone))
        if path == "/api/another":
            request = self.read_json()
            return self.send_result(run_service("another", request.get("model", ""), gone=self.gone, data=request.get("wanted") or {}))
        if path == "/api/judge":
            return self.send_json(judge(self.read_json()))
        if path == "/api/minizinc":
            request = self.read_json()
            goal = request.get("goal", True)            # or the best values of the first of ranked goals, or what another plan is wanted for
            return self.send_result(run_service("minizinc", request.get("model", ""), gone=self.gone,
                                                data={"keep": request.get("keep"), "goal": goal if isinstance(goal, (list, dict)) else bool(goal)}))
        if path == "/api/minizinc-answer":
            request = self.read_json()
            return self.send_result(run_service("minizinc-answer", request.get("model", ""), gone=self.gone,
                                                data=request.get("found") or {}))
        if path == "/api/test":
            return self.send_result(test_model(self.read_json(), self.gone))
        if path == "/api/chat":
            return self.chat(self.read_json())
        self.send_json({"error": "not found"}, 404)

    def thread_or_404(self, method):
        path = urlsplit(self.path).path
        if path.startswith("/api/threads/"):
            return self.thread(method, path.rsplit("/", 1)[1])
        self.send_json({"error": "not found"}, 404)

    def thread(self, method, tid):
        try:
            if method == "GET":
                thread = self.threads.get(tid)
                return self.send_json(thread) if thread else self.send_json({"error": "not found"}, 404)
            if method == "PUT":
                self.threads.put(tid, self.read_json())
            else:
                self.threads.delete(tid)
            return self.send_json({"ok": True})
        except ValueError as e:
            return self.send_json({"error": str(e)}, 400)

    def chat(self, request):
        try:
            upstream = _post(f"{LLM.HOST}/api/chat", chat_body(request["model"], request["messages"]), timeout=900)
        except urllib.error.HTTPError as e:
            return self.send_json({"error": e.read().decode(errors="replace")}, 502)
        except (urllib.error.URLError, OSError) as e:
            return self.send_json({"error": f"Ollama is not reachable: {e}"}, 502)
        self.send_response(200)
        self.send_header("Content-Type", "application/x-ndjson")
        self.end_headers()
        with upstream:
            try:
                for line in upstream:
                    self.wfile.write(line)
                    self.wfile.flush()
            except (BrokenPipeError, ConnectionResetError):
                pass                                   # the page stopped the reply

    def static(self, path):
        folder, name = STATIC, path.lstrip("/") or "index.html"
        if name.startswith("minizinc/"):
            folder, name = MINIZINC / "dist", name.removeprefix("minizinc/")
        file = (folder / name).resolve()
        if not file.is_relative_to(folder) or not file.is_file():
            return self.send_json({"error": "not found"}, 404)
        body = file.read_bytes()
        self.send_response(200)
        self.send_header("Content-Type", TYPES.get(file.suffix, "application/octet-stream"))
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-cache")
        self.end_headers()
        self.wfile.write(body)


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--port", type=int, default=8765)
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--open", action="store_true", help="open the playground in a browser")
    args = ap.parse_args(argv)
    try:
        server = ThreadingHTTPServer((args.host, args.port), Handler)
    except OSError as e:
        sys.exit(f"cannot listen on port {args.port}: {e.strerror or e}. Is another server running? Try --port.")
    url = f"http://{args.host}:{args.port}/"
    print(f"tablemate playground on {url} (Ctrl+C to stop)", flush=True)
    if args.open:
        # from a thread, so that a slow or missing browser never delays the server
        threading.Thread(target=webbrowser.open, args=(url,), daemon=True).start()
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    return 0


if __name__ == "__main__":
    sys.exit(main())
