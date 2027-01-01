"""An LLM writes tablemate models from requests; the models are judged against the gold engine.

    python -m bench.run --task constraints --trials 10    the LLM gets the table and writes the rest
    python -m bench.run --task full --trials 10           the LLM also designs the table
    python -m bench.run --models reference                the references: checks the harness
    python -m bench.run --solver minizinc ...             the models solved by HiGHS, not CLP(FD)
    python -m bench.run --language minizinc ...           the LLM writes MiniZinc instead: the rival
    python -m bench.run --task full --grammar ...         the replies follow tablemate's grammar (bench/grammar.py)
    python -m bench.run --task full --tables-first --rounds 5 ...    the tables in a message of their own, then up to 5 models
    python -m bench.run --report bench/results/RUN        the summary table of a run

The protocol: gemma4:12b through Ollama, thinking off; a prompt with the language (the same text
for every domain), a worked example of the same domain where there is one, and the request;
errors that stop the model from running are fed back, up to 3 models in all (--rounds). With
--tables-first the LLM decides the tables (in MiniZinc, the data and the variables) in a message before
the first model; that reply isn't one of the --rounds, but the results' "rounds" count it. The request is
read as prose: the model names its constraints as it likes, and is judged by its
plan and answer only (judge.py, plan_only), or for the collections' problems by its optimal
value. In MiniZinc, only the collections' problems can be judged, and the prompt has a guide to it
(bench/guide_minizinc.md) in the place of tablemate's (bench/guide_tablemate.md). The last usable model is judged, and the first one too, to see what the feedback changed.

A run records statistics only: results.csv (one row per attempt), summary.md (the table, by
domain) and config.txt. With --keep, also the replies and the errors sent back, in replies/, for the
dev problems only: the held-out ones are seen through their scores.
"""
import argparse
import csv
import json
import re
import statistics as st
import sys
import tempfile
import time
from datetime import datetime
from pathlib import Path

from . import gold as G
from . import grammar as Grammar
from . import judge as J
from . import llm as LLM

RESULTS = Path(__file__).resolve().parent / "results"

GUIDES = Path(__file__).resolve().parent
LANGUAGES = {"tablemate": ("tablemate", GUIDES / "guide_tablemate.md"), "minizinc": ("MiniZinc", GUIDES / "guide_minizinc.md")}


def guide(language="tablemate"):
    name, path = LANGUAGES[language]
    return f"Write the request as a model in {name}. This is its language:\n\n" + path.read_text().strip()


LABELS = "a CONSTRAINT block for each of its requirements, named after what it requires"
TASKS = {
    "constraints": f"Its table is given above. Write {LABELS}, any GLOBAL you need, and its OBJECTIVE, named after the goal, if the request has one.",
    "full": f"Write its TABLE (keep the names the request uses for things), {LABELS}, any GLOBAL you need, "
            "and its OBJECTIVE, named after the goal, if the request has one.",
}
MZN_TASK = ("Write its data (keep the names the request uses for things), its decision variables, a constraint for each of its "
            "requirements, with the requirement in a comment, in the request's words, and its solve item, with the goal if the "
            "request has one.")
REPLY = " Reply with only the model, in one ``` code block."

# The two steps of --tables-first, by language: what takes the place of the task in the first message, and the
# message after its reply. The playground has tablemate's too (web/static/tables-first.mjs).
TABLES_FIRST = {
    "tablemate": ("""Don't write the model yet: decide its tables first.

1. What do the requirements compare, count or add up? Those things are the rows.
2. Give two ways round for the main table, each as a sentence: "one row for each ..., which chooses its ...". For each, write how the hardest requirement would read.
3. Choose the one where the requirements read most simply.

Then write only the TABLE blocks you chose, with all the data of the request, in one ``` code block.""",
                  "Now write the whole model with these tables (correct them if a requirement can't be written with them): the TABLE blocks, "
                  f"{LABELS}, any GLOBAL you need, and its OBJECTIVE, named after the goal, if the request has one." + REPLY),
    "minizinc": ("""Don't write the model yet: decide its data and decision variables first.

1. What do the requirements compare, count or add up? Those things are the index sets of the arrays.
2. Give two ways round for the main decision, each as a sentence: "one variable for each ..., which is its ...". For each, write how the hardest requirement would read.
3. Choose the one where the requirements read most simply.

Then write only the data and the decision variables you chose, with all the data of the request, in one ``` code block.""",
                 "Now write the whole model with this data and these variables (correct them if a requirement can't be written with them): "
                 "its data, its decision variables, a constraint for each of its requirements, with the requirement in a comment, in the "
                 "request's words, and its solve item, with the goal if the request has one." + REPLY),
}


# --- references, tables and prompts -------------------------------------------------------

def reference_path(problem, language="tablemate"):
    name = "library_desk" if problem.id == "library" else problem.id.replace("-", "_")
    if language == "minizinc":
        return J.MZN_MODELS / problem.domain / f"{name}.mzn"
    return J.MODELS / problem.domain / f"{name}.tm"


def split_reference(problem):
    """(table, rest): the reference's TABLE block with the comments just above it, after the GLOBALs
    that its columns take their values from, and everything else but the request (the comments at the
    model's top, up to the first blank line)."""
    lines = reference_path(problem).read_text().splitlines()
    if lines and lines[0].startswith("#"):
        lines = lines[next((i for i, line in enumerate(lines) if not line.strip()), len(lines)):]
    start = next(i for i, line in enumerate(lines) if line.startswith("TABLE"))
    while start > 0 and lines[start - 1].startswith("#"):
        start -= 1
    end = start
    while end < len(lines) and lines[end].strip():
        end += 1
    table = lines[start:end]
    used = {m[1] for line in table if (m := re.search(r"\bIN\s+([A-Za-z_]\w*)\s*(#.*)?$", line))}
    data, before, own = [], [], False
    for line in lines[:start]:
        if re.match(r"[A-Z]", line):
            own = line.startswith("GLOBAL") and line.split()[1] in used
        (data if own and line.strip() else before).append(line)
    return "\n".join(data + [""] * bool(data) + table), "\n".join(before + lines[end:]).strip()


def prompt(problem, task, language="tablemate", tables_first=False):
    if tables_first:
        assert task == "full", "with the constraints task the table is given"
        whole, tail = prompt(problem, task, language), (MZN_TASK if language == "minizinc" else TASKS[task]) + REPLY
        assert whole.endswith(tail)
        return whole.removesuffix(tail) + TABLES_FIRST[language][0]
    if isinstance(problem, G.AnswerProblem):
        assert task == "full", "the collections' problems have the full task only"
        return "\n\n".join([guide(language), "--- Request ---\n" + problem.text(),
                             (MZN_TASK if language == "minizinc" else TASKS["full"]) + REPLY])
    assert language == "tablemate", "only the collections' problems can be judged in MiniZinc"
    if problem.domain not in G.EXAMPLES:
        # the new domains: no worked example of their own, only the language's
        assert task == "full", "the new domains have the full task only"
        return "\n\n".join([guide(), "--- Request ---\n" + problem.text(),
                             TASKS[task] + REPLY])
    example = G.load(problem.domain, G.EXAMPLES[problem.domain])
    ex_table, ex_rest = split_reference(example)
    table, _ = split_reference(problem)
    parts = [guide(), "--- Example request ---\n" + example.text()]
    if task == "constraints":
        parts += ["Its table:\n```\n" + ex_table + "\n```", "Its model:\n```\n" + ex_rest + "\n```"]
    else:
        parts += ["Its model:\n```\n" + ex_table + "\n\n" + ex_rest + "\n```"]
    parts.append("--- Request ---\n" + problem.text())
    if task == "constraints":
        parts.append("Its table:\n```\n" + table + "\n```")
    parts.append(TASKS[task] + REPLY)
    return "\n\n".join(parts)


def code_block(text):
    blocks = re.findall(r"^[ \t]*```[^\n]*\n(.*?)^[ \t]*```", text, re.S | re.M)
    return blocks[-1] if blocks else None


def assemble(problem, task, code):
    """The model file: for the constraints task, the reply (any TABLE block it repeats dropped, and
    the GLOBALs given with the table) followed by the given table, so that the lines of errors are those of the reply."""
    if task == "full":
        return code
    table, _ = split_reference(problem)
    given = set(re.findall(r"^GLOBAL\s+(\w+)", table, re.M))
    kept, skipping = [], False
    for line in code.splitlines():
        word = line.split()[0] if line.split() else ""
        if word == "TABLE" or word == "GLOBAL" and line.split()[1:2] and line.split()[1] in given:
            skipping = True
        elif word in ("GLOBAL", "CONSTRAINT", "OBJECTIVE"):
            skipping = False
        if not skipping:
            kept.append(line)
    return "\n".join(kept) + "\n\n" + table + "\n"


def reference_reply(problem, task, language="tablemate"):
    if language == "minizinc":
        return f"```\n{reference_path(problem, language).read_text().strip()}\n```"
    table, rest = split_reference(problem)
    return f"```\n{rest if task == 'constraints' else table + chr(10) + chr(10) + rest}\n```"


# --- attempts ----------------------------------------------------------------------------

def evaluate(problem, text, solver="clpfd", language="tablemate"):
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp) / problem.domain / f"{problem.id.replace('-', '_')}{'.mzn' if language == 'minizinc' else '.tm'}"
        path.parent.mkdir()
        path.write_text(text)
        return J.export(path, solver=solver)


def feedback(problem, exported):
    """The message for a model that can't be used, or None."""
    if exported.get("status") != "ok":
        return f"Reading your model failed:\n\n{exported.get('error')}\n\nFix it and send the whole model again."
    return None


_SCORES = ("answer_ok", "plan_ok", "optimal", "objective_ok", "unjudgeable")


def attempt(client, problem, task, rounds, solver="clpfd", language="tablemate", keep=None, tables_first=False):
    messages = [{"role": "user", "content": prompt(problem, task, language, tables_first)}]
    usage = {"prompt_tokens": 0, "output_tokens": 0, "llm_seconds": 0.0}
    first, final = None, None
    start = time.time()

    def ask():
        reply = client.chat(messages)
        for k in ("prompt_tokens", "output_tokens"):
            usage[k] += reply[k]
        usage["llm_seconds"] += reply["seconds"]
        messages.append({"role": "assistant", "content": reply["content"]})
        return reply

    if tables_first:
        ask()
        messages.append({"role": "user", "content": TABLES_FIRST[language][1]})
    for round_ in range(rounds):
        reply = ask()
        code = code_block(reply["content"])
        if code is None:
            message = "I found no code block in your reply. Reply with only the model, in one ``` code block."
        else:
            exported = evaluate(problem, assemble(problem, task, code), solver, language)
            message = feedback(problem, exported)
            if exported.get("status") == "ok":
                if round_ == 0:
                    first = exported
                final = exported
            if message is None:
                break
        messages.append({"role": "user", "content": message})
    facts = J.gold_facts(problem)
    judge = lambda exported: J.judge(problem, exported, facts, plan_only=True)
    score = judge(final) if final else judge({"status": "error"})
    first_score = judge(first) if first is not None and first is not final else score
    record = {"rounds": sum(m["role"] == "assistant" for m in messages), "usable": final is not None,
              **usage, "harness_seconds": round(time.time() - start - usage["llm_seconds"], 2),
              "judged": "answer" if isinstance(problem, G.AnswerProblem) else "plan",
              **{k: score.get(k) for k in _SCORES},
              "first_answer_ok": bool(first and first_score["answer_ok"])}
    if keep:
        keep.parent.mkdir(exist_ok=True)
        answer = (final or {}).get("answer")
        keep.write_text("\n\n".join([f"# {problem.domain}/{problem.id}: {'correct' if correct(record) else 'not correct'}",
                                     *(f"## {'Reply' if m['role'] == 'assistant' else 'Sent back'}\n\n{m['content']}" for m in messages[1:]),
                                     f"## Judged\n\n{json.dumps({'answer': answer, 'gold': getattr(problem, 'objective', None), **score}, default=str)}"]) + "\n")
    return record


SPLIT = json.loads((Path(__file__).parent / "split.json").read_text())


def split_of(domain, pid):
    return next((half for half in ("dev", "heldout") if pid in SPLIT.get(domain, {}).get(half, [])), "-")


# One row per attempt: its statistics only (no transcripts; failures are looked at in the web UI).
FIELDS = ["model", "task", "domain", "problem", "trial", "judged", "rounds", "usable", "answer_ok", "plan_ok",
          "optimal", "objective_ok", "unjudgeable", "first_answer_ok", "prompt_tokens", "output_tokens",
          "llm_seconds", "harness_seconds"]
_FLOATS = {"llm_seconds", "harness_seconds"}
_TEXT = {"model", "task", "domain", "problem", "judged", "unjudgeable"}


def _cell(value):
    return "" if value is None else int(value) if isinstance(value, bool) else value


def _value(key, cell):
    if key in _TEXT:
        return cell or None
    if cell == "":
        return None
    return float(cell) if key in _FLOATS else int(cell)


def read_results(out):
    with (out / "results.csv").open(newline="") as f:
        return [{k: _value(k, row[k]) for k in FIELDS} for row in csv.DictReader(f)]


def run(models, task, domains, ids, trials, rounds, out, think=False, log=print, split=None, solver="clpfd",
        language="tablemate", keep=False, grammar=False, tables_first=False, collections=False, first_trial=1):
    out.mkdir(parents=True, exist_ok=True)
    problems = [p for d in domains for p in G.load_all(d, ids)]
    if split:
        problems = [p for p in problems if split_of(p.domain, p.id) == split]
    if task == "constraints":                       # it gives the reference's table: collections' problems have none
        problems = [p for p in problems if not isinstance(p, G.AnswerProblem)]
    if collections or language == "minizinc":          # judged by the optimal value only
        problems = [p for p in problems if isinstance(p, G.AnswerProblem)]
    config = (f"models {' '.join(models)}; language {language}; task {task}; domains {' '.join(domains)}; problems {' '.join(ids or ['all'])}; "
              f"split {split or 'both'}; trials {trials} from {first_trial}; tables first {'on' if tables_first else 'off'}; rounds {rounds}; solver {solver}; grammar {'on' if grammar else 'off'}; thinking {'on' if think else 'off'}; "
              f"started {datetime.now().isoformat(timespec='seconds')}")
    (out / "config.txt").write_text(config + "\n")
    results = out / "results.csv"
    if not results.exists():
        with results.open("w", newline="") as f:
            csv.writer(f).writerow(FIELDS)
    referenced = [p for p in problems if reference_path(p, language).exists()]
    total = sum(len(referenced if m == "reference" else problems) for m in models) * trials
    done = 0
    rules = Grammar.grammar() if grammar else None
    for model in models:
        if model != "reference":
            LLM.Ollama(model, think=think).warm_up()
        for trial in range(first_trial, first_trial + trials):
            for p in referenced if model == "reference" else problems:
                if model == "reference":
                    client = LLM.Scripted(lambda messages, p=p: reference_reply(p, task, language), model="reference")
                else:
                    client = LLM.Ollama(model, seed=trial, think=think, grammar=rules)
                kept = keep and split_of(p.domain, p.id) == "dev"
                record = attempt(client, p, task, rounds, solver, language,
                                 out / "replies" / f"{model.replace(':', '-').replace('/', '-')}-{p.domain}-{p.id}-{trial}.md" if kept else None, tables_first)
                record = {"model": model, "task": task, "domain": p.domain, "problem": p.id, "trial": trial, **record}
                with results.open("a", newline="") as f:
                    csv.writer(f).writerow([_cell(record.get(k)) for k in FIELDS])
                done += 1
                log(f"[{done}/{total}] {model} {p.domain:10} {p.id:40} {'correct' if correct(record) else '--':7} "
                    f"({record['judged']}) usable={record['usable']} rounds={record['rounds']}{' UNJUDGEABLE' if record['unjudgeable'] else ''} "
                    f"{record['llm_seconds']:.0f}+{record['harness_seconds']:.0f}s", flush=True)
    text = report(out)
    log(text)
    return text


def correct(r):
    """The right answer: a plan that meets the request and is the best one (or "no plan" when the
    request has none), or for a collection's problem its optimal value."""
    return bool(r["answer_ok"] and not r["unjudgeable"])


def report(out):
    records = read_results(out)
    pct = lambda vs: (lambda v: f"{sum(map(bool, v))}/{len(v)}" if v else "-")([v for v in vs if v is not None])
    lines = ["| model | task | domain | judged by | split | correct | usable | unjudgeable | rounds "
             "| correct before feedback | output tokens (median) | seconds |",
             "|---|---|---|---|---|---|---|---|---|---|---|---|"]
    key = lambda r: (r["model"], r["task"], r["domain"], r["judged"], split_of(r["domain"], r["problem"]))
    for model, task, domain, by, half in sorted({key(r) for r in records}):
        rs = [r for r in records if key(r) == (model, task, domain, by, half)]
        lines.append(
            f"| {model} | {task} | {domain} | {by} | {half} | {pct(correct(r) for r in rs)} | {pct(r['usable'] for r in rs)} "
            f"| {sum(bool(r['unjudgeable']) for r in rs)} | {sum(r['rounds'] for r in rs) / len(rs):.1f} "
            f"| {pct(r['first_answer_ok'] for r in rs)} | {st.median(r['output_tokens'] for r in rs):.0f} "
            f"| {sum(r['llm_seconds'] + r['harness_seconds'] for r in rs) / len(rs):.1f} |")
    config = out / "config.txt"
    head = f"{config.read_text().strip()}\n\n" if config.exists() else ""
    text = head + "\n".join(lines) + "\n"
    (out / "summary.md").write_text(text)
    return text


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--models", nargs="+", default=["gemma4:12b"])
    ap.add_argument("--task", choices=list(TASKS), help="constraints by default; in MiniZinc, full only")
    ap.add_argument("--language", choices=list(LANGUAGES), default="tablemate", help="the language the LLM writes")
    ap.add_argument("--domains", nargs="+", default=["scheduling", "rostering"])
    ap.add_argument("--problems", nargs="+")
    ap.add_argument("--split", choices=["dev", "heldout"], help="only the problems of this half (bench/split.json)")
    ap.add_argument("--trials", type=int, default=1)
    ap.add_argument("--first-trial", type=int, default=1, help="the first trial's number, which is its seed")
    ap.add_argument("--rounds", type=int, default=3, help="the most models the LLM may send, the first one included")
    ap.add_argument("--tables-first", action="store_true",
                    help="the LLM decides the tables in a message before the first model (not counted in --rounds); for the full task")
    ap.add_argument("--collections", action="store_true", help="only the collections' problems, the ones that MiniZinc's runs have")
    ap.add_argument("--think", choices=["on", "off"], default="off")
    ap.add_argument("--solver", choices=J.SOLVERS,
                    help="what answers the models: CLP(FD), the default, or HiGHS through MiniZinc, the only one for --language minizinc")
    ap.add_argument("--grammar", action="store_true", help="the LLM can only write what tablemate's grammar accepts; for the full task")
    ap.add_argument("--keep", action="store_true", help="keep the replies and the errors sent back, for the dev problems")
    ap.add_argument("--out", type=Path)
    ap.add_argument("--report", type=Path)
    args = ap.parse_args(argv)
    if args.report:
        print(report(args.report))
        return 0
    if args.language == "minizinc" and (args.task == "constraints" or args.solver == "clpfd"):
        ap.error("--language minizinc has the full task and the minizinc solver only")
    task = args.task or ("full" if args.language == "minizinc" else "constraints")
    solver = args.solver or ("minizinc" if args.language == "minizinc" else "clpfd")
    if args.grammar and (args.language != "tablemate" or task != "full"):
        ap.error("--grammar is for whole models in tablemate: --task full")
    if args.tables_first and task != "full":
        ap.error("--tables-first is for whole models: --task full")
    if J.missing(solver):
        ap.error(J.missing(solver))
    out = args.out or RESULTS / datetime.now().strftime("%Y-%m-%dT%H-%M-%S")
    run(args.models, task, args.domains, args.problems, args.trials, args.rounds, out, think=args.think == "on",
        split=args.split, solver=solver, language=args.language, keep=args.keep, grammar=args.grammar,
        tables_first=args.tables_first, collections=args.collections, first_trial=args.first_trial)
    print(f"results in {out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
