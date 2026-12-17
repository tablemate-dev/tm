"""The playground's example problems (problems/*/*.txt), each as one model text: its reference
model (models/*/*.tm, the request in comments at its top) when it has one, else the request as
comments: [{domain, id, model, reference}]. For web/server.py and web/build.py."""
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def reference(domain, pid):
    """The reference model of a problem, by the benchmark's rule (bench/run.py's reference_path)."""
    name = "library_desk" if pid == "library" else pid.replace("-", "_")
    return ROOT / "models" / domain / f"{name}.tm"


def commented(text):
    """A text as the comment lines of a model, as the page writes them (app.mjs's commented)."""
    return "\n".join(f"# {line.rstrip()}" if line.strip() else "#" for line in text.strip().split("\n"))


def examples():
    out = []
    for p in sorted((ROOT / "problems").glob("*/*.txt")):
        domain, pid = p.parent.name, p.stem
        tm = reference(domain, pid)
        model = tm.read_text() if tm.exists() else commented(p.read_text()) + "\n"
        out.append({"domain": domain, "id": pid, "model": model, "reference": tm.exists()})
    return out
