"""The playground as a static site, with no server: SWI-Prolog runs in the browser (swipl-wasm).

    (cd web && npm install)          once: swipl-wasm and minizinc, pinned in web/package.json
    .venv/bin/python -m web.build    then web/dist/ is the site: serve it from any static host,
                                     or try it with --serve [--port 8000] [--no-open] (make site)

web/static/ is copied as it is, but for api.mjs, which becomes api-wasm.mjs: the solver is
src/service.pl in a Web Worker, models are kept in the browser, and there is no assistant and no
check against gold. The site also gets the Prolog sources (prolog/), swipl-wasm and MiniZinc (swipl/
and minizinc/, with their licences), the language, the example problems and the version (config.json), LICENSE and THIRD_PARTY.md.
"""
import argparse
import functools
import json
import shutil
import sys
import threading
import webbrowser
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

from web.examples import examples

ROOT = Path(__file__).resolve().parent.parent
STATIC = ROOT / "web" / "static"
DIST = ROOT / "web" / "dist"
SWIPL = ROOT / "web" / "node_modules" / "swipl-wasm" / "dist" / "swipl"
SWIPL_FILES = ["swipl-web.js", "swipl-web.wasm", "swipl-web.data"]
MINIZINC = ROOT / "web" / "node_modules" / "minizinc"
MINIZINC_FILES = ["minizinc.mjs", "minizinc-worker.js", "minizinc.wasm", "minizinc.data"]
PROLOG = ["tablemate.pl", "ir.pl", "correct.pl", "minizinc.pl", "service.pl"]       # what src/service.pl loads
LICENSES = ["LICENSE", "THIRD_PARTY.md"]


def build(dist=DIST):
    missing = [f for f in SWIPL_FILES if not (SWIPL / f).exists()]
    if missing:
        sys.exit(f"swipl-wasm is missing ({', '.join(missing)}): run (cd web && npm install) first")
    if missing := [f for f in MINIZINC_FILES if not (MINIZINC / "dist" / f).exists()]:
        sys.exit(f"minizinc is missing ({', '.join(missing)}): run (cd web && npm install) first")
    if dist.exists():
        shutil.rmtree(dist)
    shutil.copytree(STATIC, dist, ignore=shutil.ignore_patterns("api.mjs", "api-wasm.mjs"))
    shutil.copy(STATIC / "api-wasm.mjs", dist / "api.mjs")
    (dist / "swipl").mkdir()
    for f in SWIPL_FILES:
        shutil.copy(SWIPL / f, dist / "swipl" / f)
    shutil.copy(SWIPL.parent.parent / "LICENSE.txt", dist / "swipl" / "LICENSE.txt")
    (dist / "minizinc").mkdir()
    for f in MINIZINC_FILES:
        shutil.copy(MINIZINC / "dist" / f, dist / "minizinc" / f)
    shutil.copy(MINIZINC / "LICENSE", dist / "minizinc" / "LICENSE.txt")
    for f in LICENSES:
        shutil.copy(ROOT / f, dist / f)
    (dist / "prolog").mkdir()
    for f in PROLOG:
        shutil.copy(ROOT / "src" / f, dist / "prolog" / f)
    (dist / "prolog" / "files.json").write_text(json.dumps(PROLOG))
    config = {"language": (ROOT / "bench" / "guide_tablemate.md").read_text(), "examples": examples(),
              "minizinc": json.loads((MINIZINC / "package.json").read_text())["version"],
              "version": (ROOT / "VERSION").read_text().split()[0]}
    (dist / "config.json").write_text(json.dumps(config, ensure_ascii=False))
    size = sum(f.stat().st_size for f in dist.rglob("*") if f.is_file())
    print(f"built {dist} ({size / 1e6:.1f} MB)")


class Quiet(SimpleHTTPRequestHandler):
    """The site's files, always revalidated (a browser could otherwise keep an old api.mjs), unlogged."""
    def end_headers(self):
        self.send_header("Cache-Control", "no-cache")
        super().end_headers()

    def log_message(self, *args):
        pass


def serve(dist=DIST, port=8000, open_browser=True):
    try:
        server = ThreadingHTTPServer(("127.0.0.1", port), functools.partial(Quiet, directory=str(dist)))
    except OSError as e:
        sys.exit(f"cannot listen on port {port}: {e.strerror or e}. Is another server running? Try --port.")
    url = f"http://127.0.0.1:{port}/"
    print(f"the static playground on {url} (Ctrl+C to stop)", flush=True)
    if open_browser:
        threading.Thread(target=webbrowser.open, args=(url,), daemon=True).start()
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--serve", action="store_true", help="then serve web/dist on 127.0.0.1")
    ap.add_argument("--port", type=int, default=8000)
    ap.add_argument("--no-open", action="store_true", help="with --serve, do not open a browser")
    args = ap.parse_args()
    build()
    if args.serve:
        serve(port=args.port, open_browser=not args.no_open)
