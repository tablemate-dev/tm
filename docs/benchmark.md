# The benchmark

**There is no result to report yet.** The question is whether a local LLM (up to about 12B parameters) turns a problem's text into a correct model more often in tablemate than in MiniZinc. This page describes how that is measured. It will show a result when there is one, from the problems held out for it.

## What is measured

The LLM gets a guide to the language and the text of a problem, and writes the whole model. In the comparison it decides the tables first (in MiniZinc, the data and the variables), in a message of its own. If the model can't be used, the error goes back to the LLM, for up to 5 models in all. The last usable model is solved, and its answer is compared with the known one. Both languages get the same problems, the same number of replies, the same solver and time, and the same judge.

A model is **correct** when it runs and gives the right answer. A run also reports how many models are usable (they run), how many are correct before any feedback, the rounds, the output tokens and the time.

## The problems

- **From published collections**: 80 problems in ten domains, up to 10 each: assignment, facility location, inventory, job shop, packing, production, puzzles, rostering, routing and scheduling. 48 are from OptMATH and 32 from text2zinc, which gathers NL4OPT, MAMO, IndustryOR, NLP4LP, ComplexOR, CSPLib and hakank's models. The comparison with MiniZinc uses these.
- **Our own**: 62 problems, in eight of the domains, some of them with no plan. They are judged by their whole plan, and in tablemate only.

[`bench/collect.py`](../bench/collect.py) adds the collections' problems, downloaded to `collections/` (not versioned):
- **The text is verbatim**, followed by the collection's data where they are in a file of their own. The requirements are not numbered.
- **The answer is the optimal value** (`bench/gold/<domain>/<id>.json`). The problems have integer data and decisions, at most 450 words, and numbers up to 100,000.
- **Each was read and solved again**, with an independent CPMpy model: a problem goes in only if its text states every number that the optimum needs, and the optimum is confirmed. Of 177 candidates, 111 passed. 12 published optima were wrong, or depended on a reading that the text doesn't settle.

The sources and their licenses are in [THIRD_PARTY.md](../THIRD_PARTY.md).

### Dev and held-out

[`bench/split.json`](../bench/split.json) splits every domain in two halves. The **dev** half may be looked at to improve the language, its errors and its guide. The **held-out** half is seen only through its scores, and only a run on it can be a result. Of the collections' problems, 41 are dev and 39 held-out. Variants of a problem stay in the same half.

The guides' examples are invented ones, never the benchmark's problems.

## The judge

[`bench/judge.py`](../bench/judge.py) runs a model and judges its answer:
- **the collections' problems**: the optimal value, in the right direction;
- **our own problems**: the plan, which must meet every requirement of a gold model written in CPMpy ([`bench/gold.py`](../bench/gold.py)) and be the best one; or no plan, when the problem has none.

The reference models in [`models/`](../models) for our own problems are judged more strictly, requirement by requirement (`python -m bench.judge --references`): each `CONSTRAINT` must allow exactly the plans that gold's requirement allows. [`bench/test_judge.py`](../bench/test_judge.py) checks that the references pass and that changed ones fail: a bound off by one, a constraint left out, a wrong number.

**The solver** is CLP(FD) by default, or HiGHS through MiniZinc with `--solver minizinc`; either has 60 s. CLP(FD) is slow on problems that are mostly sums and costs, and a right model that it can't finish counts as wrong. If HiGHS itself fails, the attempt is "unjudgeable", and nothing is sent back to the LLM. Compare only runs with the same solver. HiGHS needs Node and `npm install --prefix web` (`make deps`).

## The harness

[`bench/run.py`](../bench/run.py) runs the LLM through Ollama, with thinking off by default. There are two tasks:
- **full**: the LLM writes the whole model;
- **constraints**: the reference's `TABLE` is given, and the LLM writes the rest. For our own problems only.

A run writes `config.txt` (its settings), `results.csv` (one row per attempt) and `summary.md` in `bench/results/`, which is not versioned. With `--keep` it also keeps the replies, the errors sent back and the judgement of each dev problem, never of a held-out one. The seed is the trial's number (`--first-trial` for the first one).

Use several trials: with gemma4:12b, the same setup can differ by 6 of the 41 dev problems from one trial to the next.

`--tables-first` asks for the tables in a message before the first model. `--rounds` is the most models the LLM may send, 3 by default; the reply with the tables isn't one of them, but the `rounds` in the results count it.

`--grammar` makes the LLM write under a grammar of tablemate ([`bench/grammar.py`](../bench/grammar.py), in llama.cpp's GBNF), which rules out most syntax errors. It is off by default.

## The rival: the same problems in MiniZinc

With `--language minizinc` the LLM writes MiniZinc instead. To compare:

```
D="assignment facility inventory jobshop packing production puzzles rostering routing scheduling"
O="--task full --solver minizinc --collections --tables-first --rounds 5 --split dev --trials 5"
python -m bench.run --language tablemate $O --domains $D
python -m bench.run --language minizinc  $O --domains $D
```

- **The collections' problems only** (`--collections`), as MiniZinc's models can be judged on these alone.
- **The solver is HiGHS for both**, so only the language differs.
- **A guide for each**: [bench/guide_tablemate.md](../bench/guide_tablemate.md) and [bench/guide_minizinc.md](../bench/guide_minizinc.md), with the same steps, idioms and invented examples. When one changes, change the other. The first is also what the playground gives its assistant.

Two things to keep in mind:
- text2zinc's MiniZinc models are public, so an LLM may have seen them: report its 32 problems apart from OptMATH's 48.
- The errors sent back are each language's own. A lookup with no row is an error in tablemate, while an index outside its array only leaves a MiniZinc model with no plan.
