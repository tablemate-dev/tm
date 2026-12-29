# tablemate

**tablemate** is a table-based modelling language thought to serve as a bridge (or intermediate representation, IR) between natural language and constraint solvers. You state a problem as a table with blanks and a few named rules; the solver fills them in, and every plan or conflict is reported against your own requirement specification.

**Status**: the language is in place; it is being refined in a playground (an editor, with an optional local LLM assistant), after a first series of LLM benchmark runs. The parts:
- the **tablemate** Prolog library, for modelling problems as tables over CLP(FD);
- the **language** ([docs/language.md](docs/language.md)), translated into the library's Prolog by [src/ir.pl](src/ir.pl) ([how](docs/library.md#from-a-tablemate-model-to-the-library));
- 10 problems written by hand in Prolog (`.pl`) as well as in tablemate;
- scheduling and rostering problems with known outcomes and reference models (`.tm`), and 24 problems in six new domains (assignment, packing, routing, job shop, inventory, facility location), with gold models and a few references so far;
- 80 problems from published collections (text2zinc, which gathers NL4OPT, MAMO, IndustryOR, NLP4LP, ComplexOR, CSPLib and hakank's; and OptMATH), verbatim, with their optimal value as gold, each re-solved independently ([how](docs/benchmark.md#the-problems));
- the **benchmark** ([docs/benchmark.md](docs/benchmark.md)): an LLM writes the model, the harness feeds its errors back, and a judge compares the result with an independent gold model, requirement by requirement;
- the **playground** (`web/`): write, check and solve a model in an editor, with a request above it and an optional local assistant whose proposals are tested before you apply them.


## Why tablemate?

**A modelling language that a person and a local LLM can both read.** From a problem described in words, a small local LLM turns it into a tablemate model that can be checked and solved.

### The problem

Rosters, timetables, deliveries, production plans: constraint solvers have handled these for decades. The hard part is getting from "Bob can't work on Monday" to something a solver accepts. That takes a specialist, or an LLM.

An LLM can write the model, but then who checks it? A model that runs isn't necessarily right. It can leave a rule out, or misread one, and still return a neat plan. The person who knows the problem is the one who could notice, and languages such as MiniZinc, AMPL or Python with OR-Tools were designed for engineers.

So the open question isn't only "can an LLM write it?", but **"can the person who asked tell whether it is right?"**

### The idea

> Ann, Bob and Cleo cover the desk from Monday to Thursday. Someone must be there every day. Nobody works more than two days. Bob can't do Monday. Use Cleo as little as possible.

```
TABLE rota
    KNOWN   Person IN (Ann, Bob, Cleo)
    KNOWN   Day    IN (Mon, Tue, Wed, Thu)
    UNKNOWN Works  IN 0..1

CONSTRAINT someone_every_day
    FOREACH d IN DOMAIN(rota.Day)
    MUSTBE COUNT(rota[Day = d, Works = 1]) >= 1

CONSTRAINT at_most_two_days_each
    FOREACH p IN DOMAIN(rota.Person)
    MUSTBE COUNT(rota[Person = p, Works = 1]) <= 2

CONSTRAINT bob_not_on_monday
    MUSTBE rota[Person = Bob, Day = Mon].Works = 0

OBJECTIVE few_days_for_cleo
    MINIMIZE COUNT(rota[Person = Cleo, Works = 1])
```

The best plan needs no Cleo: Ann takes Monday and Thursday, Bob Tuesday and Wednesday. If everyone could work one day at most, there would be no plan, and the answer would say why:

```
No plan. These constraints cannot hold together:
  at_most_two_days_each
  someone_every_day
```

What makes it different:

- **Everything is a table.** `KNOWN` columns are the facts, `UNKNOWN` columns are what the solver decides, and the plan is the same table, filled in. There are no arrays or index sets.
- **Things have names, not positions.** `rota[Person = Bob, Day = Mon]` says what it means, and it is the same as `rota[Day = Mon, Person = Bob]`. Nothing depends on the order of a list.
- **Every requirement has a name.** The model reads as a checklist of the request, and a conflict is reported in the same words.
- **Errors say what to write.** `the table has no column Work; its columns are Person, Day, Works`. This helps a person, and lets an LLM correct itself before anything is solved.
- **The solver is not ours.** tablemate translates to established ones: CLP(FD) in SWI-Prolog, or HiGHS through MiniZinc.

### Why local LLMs?

- **Privacy.** Rosters, costs and customers are data that many companies can't send to an outside service.
- **Cost and independence.** It runs on one consumer graphics card, with no fee per request, and works offline.
- **It is where help is needed.** Larger models write formal languages better, though not reliably: on a public set of 100 industrial problems, a frontier model got 57% right in MiniZinc (https://arxiv.org/abs/2607.20456).

The price is that no LLM has seen tablemate in its training. It learns the language from a guide in its prompt, of about 10,000 tokens.

### Where we are

- The language, both solvers, and a playground with an optional local assistant all work.
- With only the guide, gemma4:12b writes tablemate about as well as MiniZinc, which has been public for many years. We don't claim that it writes it better. A benchmark will be published when there is a result to show.
- What it gets wrong is now mostly **meaning, not syntax**: a rule that the request takes for granted, or the end of a month taken for its start.

That is why we look beyond a single attempt:

1. **Several attempts, one answer.** The LLM writes a few independent models, all are solved, and the answer most of them agree on wins. Agreement also says how far to trust it. *(In a trial on 44 problems, five attempts of gemma 4 12B got 35 right, and 23 answers had at least four that agreed on, all right.)*
2. **A person in the loop.** Where the models disagree, show the plans and the rules that differ, in words the person used.
3. **A fine-tuned model** (work-in-progress).


## Repository layout

| Folder/File | Description |
| --- | --- |
| `problems/` | every problem as text only |
| `src/tablemate.pl` |      the library | 
| `src/ir.pl` |             the translator: parser, checks, and translation of a `.tm` model into Prolog for the library |
| `src/answer.pl` |         command line: the best plan, or a minimal conflict (`.pl` or `.tm` models) |
| `src/answer_minizinc.mjs` | the same for `.tm` models, solved by HiGHS through MiniZinc (Node and `npm install --prefix web`) |
| `src/translate.pl` |      command line: the Prolog an `.tm` model is translated into |
| `src/service.pl` |        a model's text in, its tables, constraints and answer out as a dict (for front ends; also meant for swipl-wasm) |
| `src/minizinc.pl` |       a model written in MiniZinc, for the second solver, and its plan checked on its way back |
| `web/` |                  the playground: an editor to write, check and solve models, with an optional local assistant ([web/README.md](web/README.md)) |
| `web/build.py` |          the playground as a static site (`web/dist/`), with SWI-Prolog in the browser (swipl-wasm, `web/package.json`) |
| `models/` |               reference models in tablemate (`.tm`); 10 of them also in Prolog (`.pl`) |
| `docs/` |                 the documentation (below) |
| `tools/vscode-tablemate` | a VS Code extension for `.tm` files: syntax and semantic highlighting (`make vsix`; see its README) |
| `tools/release.py`, `tools/sync_version.py` | `make release` and `make generate`/`make check` (see [Version](#version)) |
| `Makefile` |              builds, tests and runs everything (`make help`) |
| `handover.md`  |          where things stand, and what to build next |
| `tests/` |                the library's and the IR's tests, and each `.pl`/`.tm` pair against its known outcome |
| `bench/` |                the LLM benchmark (Python): gold models, judge, harness |
| `bench/split.json` |          the dev and held-out halves of the problems |
|  `bench/gold/` |               each problem's gold model (JSON from experiment-2; a CPMpy module for the new domains; for the collections' problems, a JSON with the optimal value) |
|  `bench/collect.py` |          the collections' problems: chosen from `collections/` (downloaded, not versioned), written to `problems/` and `bench/gold/` |
|  `bench/minizinc/` |            the rival: MiniZinc's guide for the LLM, five references in MiniZinc, and the script that solves a model |
|  `bench/meaning.py` |          the judge for the new domains: plans compared by meaning, whatever the table |
|  `bench/gold.py` |             the gold engine (CPMpy and OR-Tools) |
|  `bench/export.pl` |           a model as JSON: its rows, each constraint's CLP(FD) goals, its answer |
|  `bench/judge.py` |            compares a model with its gold, requirement by requirement (by its answer, for the collections' problems) |
|  `bench/test_judge.py` |       the judge's tests: references pass, mutations of them fail |
|  `bench/verdict.py` |          the plan a model found against gold, whatever its table's shape (for the playground) |
|  `bench/run.py`, `bench/llm.py` |      the harness: prompt, LLM (Ollama), feedback rounds, report |
|  `bench/grammar.py`, `bench/test_grammar.py` | tablemate's grammar in GBNF, for `bench.run --grammar`: the LLM can only write what reads; it also checks files against it |
|  `bench/results/` |            runs (not versioned): per run, `results.csv` (one row of statistics per attempt) and `summary.md` |
|  `bench/experiments/` |        past runs, kept for reference (not versioned) |
| `pyproject.toml` |        the benchmark's Python dependencies (uv) |
| `LICENSE`, `THIRD_PARTY.md` | the MIT License, and the third-party material that keeps its own (swipl-wasm, CodeMirror, the fonts, the collections' problem texts) |


## Usage

```
swipl src/answer.pl models/*/*.pl                     # every model: its best plan, or a conflict
swipl src/answer.pl models/*/*.tm                     # the same, from tablemate
node src/answer_minizinc.mjs models/*/*.tm             # the same with HiGHS, a mixed-integer solver, through MiniZinc
swipl src/translate.pl models/rostering/ward.tm       # the Prolog a tablemate model is translated into
swipl -g run_tests -t halt tests/tablemate_tests.pl   # 173 tests, about 13 s
```

`make` installs what is missing (the Python environment, the npm packages) and builds the editor's bundle, the static playground and the VS Code extension; `make help` lists the targets:

```
make playground    # the playground's server, opened in a browser (Ollama for the assistant); PORT=n, OPEN=0
make serve-site    # the static playground (web/dist), served as it would be online, and opened
make vsix          # tools/vscode-tablemate/tablemate-<VERSION>.vsix, to install in VS Code
make test          # the Prolog, Python and Node tests
```

The playground's models are saved in `web/threads/` (not versioned).


## Requirements

SWI-Prolog 9 with its `library(clpfd)`. 

The benchmark also needs Ollama and Python (`make deps`, or `uv sync`):

```
.venv/bin/python -m bench.judge --references              # every reference model against its gold
.venv/bin/python -m unittest bench.test_judge             # the judge's tests
.venv/bin/python -m unittest bench.test_comparison        # the MiniZinc and tablemate examples mean the same
.venv/bin/python -m unittest bench.test_grammar           # the grammar's: it accepts every model
.venv/bin/python -m bench.run --models reference --task full    # the harness, on the references
.venv/bin/python -m bench.run --task constraints --trials 10    # an LLM run (gemma4:12b by default)
```

CLP(FD) answers the models; `--solver minizinc` has HiGHS do it, in `bench.judge` and `bench.run` ([how](docs/benchmark.md#the-judge)). With `--language minizinc`, the LLM writes MiniZinc instead, for comparison ([how](docs/benchmark.md#the-rival-the-same-problems-in-minizinc)).

Several LLMs have been tried on a consumer 10GB GPU: `gwen3.5:9b`, `bonsai-2:9b`, `ornith-1.5:9b`, and `gemma4:12b`. Only the latter gave acceptable results, so we set a 12B LLM as the bare minimum. 



## Version

The `VERSION` file (`NUMBER DATE`) is the single source of truth: the playground shows it next to its name, and `make vsix` names the extension after it. `make generate` copies it into the VS Code extension's `package.json` and `package-lock.json`; `make check` fails if they differ. Changes are described under "## Unreleased" in [CHANGELOG.md](CHANGELOG.md) as they are made.

```
make release VERSION=x.y.z [SUMMARY="title"] [DATE=YYYY-MM-DD] [SKIP_TESTS=1] [ALLOW_DIRTY=1]
```

checks that the version is above the current one, that its tag is new and that the worktree is clean (`ALLOW_DIRTY=1` puts the uncommitted changes in the release commit); turns "## Unreleased" into "## x.y.z (DATE)" and updates `VERSION`; runs `make generate`, `make check` and `make test` (not with `SKIP_TESTS=1`); then makes the commit "Release x.y.z[: SUMMARY]" and the tag `vx.y.z`. If a step fails, `VERSION` and the changelog are put back. Nothing is pushed: the last line printed is the command to do it.

## Documentation

- [docs/language.md](docs/language.md): **the language**: a first example, how to get from a request to a model, the reference, idioms, and every form the translator accepts.
- [docs/mzn_tm_comparison.md](docs/mzn_tm_comparison.md): the same things written in MiniZinc and in tablemate, side by side, for those who know MiniZinc. Every pair of examples is tested to mean the same.
- [bench/guide_tablemate.md](bench/guide_tablemate.md): the language as the LLM is told it, shorter, with one form for each idiom: for the benchmark and for the playground's assistant. [bench/guide_minizinc.md](bench/guide_minizinc.md) is MiniZinc's, for the benchmark.
- [docs/library.md](docs/library.md): how a tablemate model is translated into Prolog and checked (with its error messages), the Prolog library and the 10 problems written in it by hand, notes on CLP(FD), SICStus and Picat, and the planned API that mirrors the language.
- [docs/benchmark.md](docs/benchmark.md): the LLM benchmark: reference models, gold, judge, harness, the dev/held-out split. No result yet.

## License

MIT, © 2026 Mauro DiNuzzo ([LICENSE](LICENSE)). Third-party code, fonts and the collections' problem texts (`problems/optmath-*`, `hakank-*`, ...) keep their own licenses: see [THIRD_PARTY.md](THIRD_PARTY.md).
