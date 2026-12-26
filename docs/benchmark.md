# The benchmark

The question it answers: given a problem's text, can an LLM write a correct tablemate model, and does the language help it compared with the earlier ones?

Earlier runs below retain the syntax used at the time (`GIVEN`, `CHOOSE`, `FIND`, `WHERE`, `BY`, `IMPLIES`, lower-case keywords), which is now an error. Current models use `KNOWN`, `UNKNOWN`, lookups (`t[Col = v]`) and quoted requirement labels: see [language.md](language.md).

## Reference models and gold

Every problem with a known outcome has a reference IR model in [`models/`](../models): 23 scheduling and 15 rostering problems, plus the two worked examples (chores and library_desk), 40 in all. The 31 written for the benchmark were checked by the judge only, not by the test suite. The gold models in [`bench/gold/`](../bench/gold) are experiment-2's: a JSON description of each problem's requirements, built into CPMpy by [`bench/gold.py`](../bench/gold.py), independently of tablemate.

## The judge

[`bench/judge.py`](../bench/judge.py) runs [`bench/export.pl`](../bench/export.pl) on a model. It gets back the rows and, for each constraint, the CLP(FD) goals the constraint posts, read with `copy_term/3` as residual goals over the table's chosen cells. It also gets the model's answer: its plan and objective value, or its conflict. It translates the goals into CPMpy, maps each row to the gold model's variables by name (a scheduling task to its step, a rostering person and shift to its boolean), and checks:
- **each requirement**: the model's constraint n allows exactly the plans gold's requirement n allows, within the table;
- **the whole model**: the same plans as gold, on gold's relaxed probe;
- **the answer**: the optimum, a valid plan, or a conflict that is minimal in gold.

That is the full judge, used for the references (`python -m bench.judge --references`). **Since December 16 the benchmark's runs judge the plan and the answer only** (`plan_only`): the request is read as prose, and the model labels its constraints in its own words, so they can't be matched to numbered requirements. A model is **correct** when its plan meets every requirement of gold and is the best one, or when it finds no plan and gold has none (its conflict is not checked: its labels aren't gold's numbers). Before, a model was correct when all of the above held, and the constraint numbers were those of the text. [`bench/test_judge.py`](../bench/test_judge.py) checks that the 40 references pass, and that mutations of them fail: a bound off by one, a constraint left out, a wrong number, a table with renamed values. It also checks that rewritings pass: a requirement stated with given-value tests in `MUSTBE`, or with `IMPLIES`.

**What answers the models** (December 22): CLP(FD) by default, or HiGHS through MiniZinc with `--solver minizinc`, in `bench.judge` and `bench.run`; either has 60 s. CLP(FD) is slow on problems that are mostly sums and costs, and a right model that it can't finish counts as wrong. The rest of the judge is the same, and Prolog checks HiGHS's plan. If HiGHS itself fails, the attempt is "unjudgeable" and nothing is sent back to the LLM. The solver is in the run's `config.txt`: compare runs that used the same one. It needs Node and `npm install --prefix web` (`make deps`). On the references, the two give the same answers but for complexor-facility-location, which only HiGHS finishes.

## The harness

[`bench/run.py`](../bench/run.py) prompts the LLM with the language (since run 3, all of [language.md](language.md); runs 1 and 2 had a one-page summary), a worked example from the same domain (chores or library_desk), and the problem's text. There are two tasks:
- **constraints**: the reference `TABLE` is given, and the LLM writes the `CONSTRAINT` and `OBJECTIVE` blocks;
- **full**: the LLM also designs the table.

When a model can't be used (an error from the translator or while it runs), the message goes back to the LLM, for up to 3 rounds; constraint numbers are no longer checked. In the constraints task the given table is appended after the reply, so line numbers in messages are the reply's own. The report gives, per model, task, domain, how it is judged (plan, or answer for the collections' problems) and half: correct, usable, unjudgeable, rounds, correct before any feedback, output tokens and seconds. On the references, both tasks score 100%. A run records statistics only: `results.csv`, one row per attempt, and `summary.md`, the table with the run's settings. Replies are not kept, unless with `--keep`: then each dev problem's replies, the errors sent back and the judgement are in `replies/`, one file per attempt (never for held-out problems). Runs before December 16, with their transcripts and the older scores (correct models, equivalent requirements, minimal conflicts), are in `experiments/experiment-5/results/`.

### The rival: the same problems in MiniZinc

The project's assumption is that a local LLM writes tablemate models better than MiniZinc. `--language minizinc` tests it: the LLM writes MiniZinc for the same requests, with the same number of replies, errors fed back the same way, and the same judge. To compare:

```
python -m bench.run --task full --solver minizinc --split dev --domains assignment facility inventory jobshop packing production puzzles rostering routing scheduling
python -m bench.run --language minizinc           --split dev --domains assignment facility inventory jobshop packing production puzzles rostering routing scheduling
```

- **The collections' problems only.** They are judged by their optimal value, whatever the language. Our own problems need the plan mapped onto gold's names, so they are left out of the MiniZinc run: compare it with the "answer" rows of tablemate's.
- **The solver is HiGHS for both**, within 60 s, so only the language differs.
- **A guide for both.** The prompt has [bench/minizinc/guide.md](../bench/minizinc/guide.md) in the place of [language.md](language.md): the same invented examples and the same idioms, translated, plus MiniZinc's common mistakes. It is about as long (the prompt is about a fifth shorter). The tests solve every example in it.
- **References**: five dev problems in `bench/minizinc/<domain>/`, with the names of the `.tm` ones (`--models reference`, or `bench.judge FILE.mzn`).
- **Keep in mind**: 32 of the 80 problems come from text2zinc, whose MiniZinc models are public, so an LLM may have seen them: report them apart from OptMATH's 48. The errors fed back are each language's own; "correct before feedback" shows what the language does without them. A lookup with no row is an error in tablemate; an index outside its array only makes a MiniZinc model have no plan, with a warning that isn't fed back. The dev half was used to tune tablemate: only the held-out half is a fair test.

#### Pilot (December 22, gemma4:12b, 41 dev problems, 1 trial)

| | MiniZinc | tablemate |
|---|---|---|
| correct | **25/41** | **17/41** |
| usable (the model runs) | 35/41 | 24/41 |
| correct before feedback | 13/41 | 10/41 |
| correct when usable | 25/35 | 17/24 |
| OptMATH, correct | 15/23 | 10/23 |
| text2zinc, correct | 10/18 | 7/18 |
| output tokens (median) | 971 | 1308 |

Both are right on 15 problems, only MiniZinc on 10, only tablemate on 2 (sign test: p = 0.04, one trial). MiniZinc's lead is no larger on text2zinc's problems, whose models are public. **The difference is in models that don't run**: once a model runs, it is right about 7 times in 10 in either language. MiniZinc also recovers more from its errors (12 problems against 7).

What stopped tablemate's models (a problem may have several):

- **Forms that gemma expects and tablemate lacks**: a choice between two numbers, `c ? a : b` (3 problems); a remainder, `%` (2); bounds that are names or columns, `1..m`, `EarlyLimit..LateLimit` (2); decimals (2).
- **Conditions on another table inside brackets** (3): `consultants[COUNT(projects[...]) > 0]`, `dispersion[NodeA IN locations[Selected = 1], ...]`. The product `x.Value * sites[Node = x.From].Selected * sites[Node = x.To].Selected` works, but neither the guide nor the error says so.
- **Rules stricter than they need to be**: `in` for `IN` (3 problems, each a lost reply), a `FOREACH` after a statement (2), `HOLDS` with statements, a trailing comma.
- **Errors that don't say what is wrong**: "cannot read ...: a statement is FOREACH ..., MUSTBE ..." or "a column is KNOWN ...", three times in a row for the same line in several problems.
- **Long tables**: complexor-facility-location's 200 tuples, and optmath-127326, filled the context (`NUM_CTX`, 16384 tokens), so their last reply was cut off. MiniZinc wrote complexor's matrix in a fifth of the tokens, in one reply.
- **A bug**: `ROWS (p, c) OF t`, where `t` has no columns `p` and `c`, silently makes one row of the names `p` and `c` (optmath-64449 ran, and was wrong).

MiniZinc's own errors: lists for an index that starts at 0 (`array1d`), `->` on 0..1 variables, and syntax. Neither language solved any of the 4 routing problems.

#### Rerun (December 24, same settings)

After the pilot's fixes, `IF ... THEN ... ELSE`, the matrix form and ranges with computed ends:

| | MiniZinc | tablemate, pilot | tablemate, now |
|---|---|---|---|
| correct | **25/41** | 17/41 | **20/41** |
| usable (the model runs) | 35/41 | 24/41 | 25/41 |
| correct before feedback | 13/41 | 10/41 | 13/41 |
| output tokens (total) | 48,519 | 76,638 | 63,293 |

- **Not conclusive**: tablemate gained 6 problems and lost 3 (sign test: p = 0.51). Only MiniZinc is right on 9, only tablemate on 4 (p = 0.27).
- **MiniZinc's replies were the same, token for token**: a trial's seed is its number, and the same run from a freshly loaded model gave the same replies. (Not always: a later run with the same seed and prompts, on a model that was already loaded, gave others, probably because of what the server had cached.) The rerun of MiniZinc therefore says nothing about chance. Any change to tablemate's guide gives new replies, so part of its change is chance: measuring it takes more trials (`--trials`).
- **The difference is still in models that don't run** (16 against 6). Of those that run, 20 of 25 are right in tablemate, 25 of 35 in MiniZinc.
- **Use of the new forms**: `IF` in 9 problems, a computed range in about 5, the matrix form in none: complexor's tuples filled the context again. `in` for `IN` cost a reply or more in up to 5 problems.
- **A misleading error**, fixed since: in still-life and rogo, a right range (`x IN c.x - 1..c.x + 1`) was blamed for a mistake elsewhere in the statement.

#### Five trials (December 24, gemma4:12b, the same 41 dev problems)

| mean of 5 trials, of 41 problems | MiniZinc | tablemate |
|---|---|---|
| correct | **25.8** (23 to 29) | **18.6** (15 to 21) |
| usable (the model runs) | 32.2 | 25.4 |
| correct before feedback | 15.2 | 12.8 |
| correct when usable | 129/161 | 93/127 |
| output tokens per trial | 52,662 | 63,576 |

- **MiniZinc is ahead by 7.2 problems of 41** (95% interval 2.0 to 12.2, bootstrap over the problems). With this LLM the project's assumption doesn't hold, on the half that tablemate was tuned on.
- **The changes since the pilot have no visible effect**: the pilot's 17 and the rerun's 20 are both within the trials' 15 to 21. One trial can't show a change of a few problems.
- **Repairs are the larger part of the gap**: when the first reply doesn't run, MiniZinc ends up right in 53 of 103 attempts, tablemate in 29 of 127. First replies that run: 102 and 78 of 205.
- **By domain** (correct attempts, MiniZinc and tablemate): even in packing (21 and 21 of 25), tablemate ahead in production (14 and 18 of 25), behind in assignment (17 and 8 of 20), routing (9 and 3 of 20), jobshop (6 and 1 of 10), inventory (5 and 1 of 15), rostering (12 and 7 of 25).
- **What stops tablemate's models** is spread over dozens of errors. The most common first one (16 attempts, 10 problems) is an empty `CONSTRAINT`, usually with just a comment such as "handled in the objective", where `HOLDS` is asked for. `in` for `IN` is in 11 attempts.

#### Five trials after the work on repairs (December 26, tablemate only)

The changes: no `HOLDS` (a `CONSTRAINT` may have no statements), all of a model's errors reported at once, and errors that show the fix with the model's own names. No other addition to the language.

| of 41 problems, mean of 5 trials | tablemate, before | tablemate, after | MiniZinc |
|---|---|---|---|
| correct | 18.6 (15 to 21) | **21.6** (19 to 23) | 25.8 (23 to 29) |
| usable (the model runs) | 25.4 | 30.4 | 32.2 |
| correct before feedback | 12.8 | 12.6 | 15.2 |
| first reply doesn't run: right in the end | 29/127 | 45/124 | 53/103 |
| output tokens per trial | 63,576 | 68,362 | 52,661 |

- **+3.0 problems** (95% interval 0.2 to 5.8, bootstrap over the problems), all from repairs: the first replies are as good as before. The errors were tuned on these same problems, so only the held-out half can confirm it.
- **The difference from MiniZinc is 4.2** (95% interval -1.2 to 9.4): no longer clear, and not gone. MiniZinc's trials are those of December 24.
- **What is left**: fewer first replies that run (81 of 205, against 102), and models that run but are wrong (44 of 152).

#### Five trials under a grammar (December 26, tablemate only)

The same code and guide, but the LLM can only write what tablemate's syntax allows, with any names (`bench.run --task full --grammar`, [`bench/grammar.py`](../bench/grammar.py)). Without a grammar and with the same settings, the server used here gives the same replies as Ollama, so the trials above are the comparison.

| of 41 problems, mean of 5 trials | without the grammar | with it |
|---|---|---|
| correct | 21.6 (19 to 23) | **21.2** (19 to 26) |
| usable (the model runs) | 30.4 | 29.8 |
| correct before feedback | 12.6 | 14.0 |
| first replies that run, of 205 | 81 | 93 |
| first reply doesn't run: right in the end | 45/124 | 36/112 |
| output tokens per trial | 68,362 | 77,050 |

- **No gain**: -0.4 problems (95% interval -3.4 to 2.6, bootstrap over the problems).
- **The errors move**: first replies sent back mainly for their syntax fall from 55 to 19, and those for a wrong name, column or row rise from 20 to 38. A malformed line was often the sign of a model that gemma didn't know how to state.
- **Repairs do worse**, 32% against 36%, and models that run but are wrong are as many (43 and 44).
- **What a grammar must not do**: a first version, stopped after 131 attempts (64 correct, 72 without a grammar), allowed only code, and blocked neither long comments nor ambiguous readings. gemma can't leave the block to think again, and filled its context with comments in 14 attempts; nested lookups slowed the server to a stop. Before that, blocking decimals gave `0*0*0 + 0*0*0 + ...` in the place of `0.5`. The grammar was corrected on these same problems.

## First runs (smoke tests)

gemma4:12b (Ollama, thinking off), on cloud-migration, exams, museum and ward, one trial per task:
- the first run showed mostly language friction: raw Prolog errors, an unhelpful "cannot read", lowercase `in`, `[...]` lists, given-value tests inside `MUSTBE`, invented `IF ... THEN`, two loops in one block. That led to the messages and leniency described [in language.md](language.md), and to `IMPLIES`;
- after that, **scheduling** went through cleanly: 4/4 usable models, 3/4 correct, mostly without feedback;
- **rostering** is the hard domain: about half of the models are usable after feedback, and 1 in 4 is correct, in both tasks. The errors left are modelling ones: filtering rows on a chosen value (`WHERE r.Works = 1`), "the next day" past the last day, and arithmetic on shift names. They are reported clearly, but the model doesn't always manage to restate the requirement.

These four problems were used to tune the messages, so they are no longer a fair test of them.

## Dev and held-out problems

[`bench/split.json`](../bench/split.json) splits the 38 problems in two halves: **dev** (17: 7 rostering, 10 scheduling, including the four above) and **held-out** (21: 8 and 13). Near-duplicate pairs (ward and ward-short, ...) stay in the same half, and both halves have problems without a plan in about the same proportion. The plan:
1. run all 38 (5 trials, both tasks);
2. improve the language, messages and prompt by looking at the dev half's transcripts only;
3. run all 38 again: the dev half shows whether the changes work, the held-out half whether they carry over to problems they weren't made for.

`--split dev` or `--split heldout` restricts a run to one half, and the report gives each half its own line.


## Runs 1 and 2 (gemma4:12b, 5 trials, all 38 problems)

Run 1 used the language as described above, minus the changes that came out of it. Between the runs, looking at the dev half's rostering transcripts only, these changes were made:
- a test on a chosen column in the `WHERE` of a `FOREACH` became a guard rather than an error;
- `FOREACH x IN low..high`, and lower-case `sum count max min`;
- the errors of all blocks are reported at once;
- better messages for the dev half's commonest mistakes: given tests alone in `MUSTBE` ("Jo only works afternoons"), a `SUM ... BY` total used as a group's value, `IF`, `WHERE` in parentheses or after a `MUSTBE`, chained `IMPLIES`.

Correct models (strict: see [below](#strict-scoring); in parentheses, usable models), after up to 3 rounds of feedback:

| task | domain | half | run 1 | run 2 |
|---|---|---|---|---|
| constraints | rostering | dev | 7/35 (10) | 12/35 (18) |
| constraints | rostering | held-out | 12/40 (23) | 11/40 (23) |
| constraints | scheduling | dev | 47/50 | 48/50 |
| constraints | scheduling | held-out | 65/65 | 65/65 |
| full | rostering | dev | 3/35 (12) | 8/35 (14) |
| full | rostering | held-out | 12/40 (22) | 8/40 (21) |
| full | scheduling | dev | 45/50 | 50/50 |
| full | scheduling | held-out | 64/65 | 65/65 |

- **Scheduling is solved** at this size, in both tasks, mostly at the first reply.
- **Rostering's first replies are almost never usable** (0–6 of 35–40 in every half and run); everything rostering scores comes through feedback. When a model is usable, it is mostly correct.
- **The changes doubled the dev half and did nothing for the held-out half**, within the noise of 40 samples (about ±8 points each). They fixed the dev problems' particular mistakes, not what makes rostering hard.

(Run 1's "before feedback" columns were recomputed from its transcripts: the harness had scored the first *usable* reply instead of the first reply, which is fixed.)

## Run 3: the whole of language.md as the prompt

The only change from run 2 is the prompt: [language.md](language.md) (about 1,900 words with the example and the request) instead of the one-page summary (about 800). Its examples are invented, and it states the idioms of the commonest dev mistakes: "only", "how many per group" (the filter inside the `SUM`, the group in `BY`), "the next day".

Correct models, strict (usable; correct at the first reply):

| task | domain | half | run 1 | run 2 | run 3 |
|---|---|---|---|---|---|
| constraints | rostering | dev | 7 (10; 0)/35 | 12 (18; 0)/35 | 6 (31; 0)/35 |
| constraints | rostering | held-out | 12 (23; 5)/40 | 11 (23; 1)/40 | 15 (31; 12)/40 |
| constraints | scheduling | dev | 47/50 | 48/50 | 49/50 |
| constraints | scheduling | held-out | 65/65 | 65/65 | 61/65 |
| full | rostering | dev | 3 (12; 1)/35 | 8 (14; 0)/35 | 3 (31; 0)/35 |
| full | rostering | held-out | 12 (22; 3)/40 | 8 (21; 2)/40 | 13 (29; 10)/40 |
| full | scheduling | dev | 45/50 | 50/50 | 44/50 |
| full | scheduling | held-out | 64/65 | 65/65 | 63/65 |

- **Rostering models are now usable**: about 30 of 35–40 in each half, up from 10–23. The language is no longer what stops them.
- **Correct models barely moved**: the usable models are now wrong rather than unreadable. The held-out half's first replies improved (10–12 correct, from 1–5).
- **Why the dev models are wrong** (from their final models; the judge now records the wrong requirements):
  - **kitchen 1, "Dinners need three cooks, lunches two"**: gemma writes exactly three; gold reads at least three, as it reads "needs" everywhere. Kitchen is the only text with a bare "need three", so the text is ambiguous here (and in "needs one of the two chefs");
  - **museum 4 and 5, "Jo only works afternoons", "Kai must work Saturday evening"**: the person is dropped, so the rule applies to every guard (`FOREACH r IN roster MUSTBE r.Works = 1 IMPLIES r.Part = afternoon`);
  - **ward 2, "Each day shift must have at least one senior nurse"**: an extra, stronger statement alongside the right one, or "only seniors work day shifts".
- **Scheduling dipped slightly.** In cloud-migration-short (full task, 5/5 wrong) the horizon went into the table (`CHOOSE Window IN 1..4`), so no conflict can name it. language.md now says not to do that.

### Is `FOREACH x IN SUM(... BY ...)` a friction point?

38 of rostering's 82 requirements are written as a loop over a `SUM ... BY` (scheduling has 23, as `COUNT ... BY`, and gets them right).
- **As syntax, it was, in runs 1 and 2:** about a third of the dev half's first-round errors were attempts to loop over groups and use the group's key (`FOREACH shifts IN SUM(... BY r.Shift)` then `r.Shift = shifts`, or `... BY r.Meal) IF r.Meal = dinner`). language.md's "how many, per group" idiom removed these in run 3.
- **As meaning, hardly, in run 3.** Among usable models, these requirements are wrong 16–27% of the time, against 0–7% for pairs and row rules in the held-out half. But nearly all of those errors are on bare numbers that gold reads as lower bounds:
  - kitchen 1, "Dinners need three cooks";
  - kitchen 2, "Every dinner needs one of the two chefs";
  - night-security 1, "Two guards every night".

  gemma writes `=` for each. The same goes for soup-kitchen 6, "Gus comes only once" (a single `SUM`), where gold reads at most once. Without these, the held-out half has 1 wrong loop in about 60.

## Strict scoring

Until run 3, the report's "correct model" column was the whole-model check alone. That check runs on gold's relaxed probe, which for a problem without a plan leaves one requirement out, so a wrong requirement there went unseen: night-security's "exactly two guards" was counted correct. The column is now the judge's strict check: the right answer, the same plans as gold, every requirement equivalent on its own, and the right constraint numbers. Runs 1–3 were rescored from their records; their "before feedback" columns from the first replies already judged right at the time, since the translator has grown since.

## Ambiguous texts, reworded

After run 3, four requirements in five problems were reworded so that their bounds say what gold reads, in the gold files and in `problems/`. Runs 1–3 used the old wording.

| problem | old | new |
|---|---|---|
| kitchen, kitchen-tight 1 | Dinners need three cooks, lunches two. | Dinners need at least three cooks, lunches at least two. |
| kitchen, kitchen-tight 2 | Every dinner needs one of the two chefs, Tom or Uma. | Every dinner needs at least one of the two chefs, Tom or Uma. |
| night-security, night-security-four 1 | Two guards every night. | At least two guards every night. |
| soup-kitchen 6 | Gus comes only once. | Gus comes at most once. |

## The Prolog baseline

Run 4 only (the option and its documentation, `docs/prolog.md`, have since been removed: the approach is dismissed). `--language prolog` gave the LLM a Prolog guide instead of language.md, and the worked example as hand-written Prolog (chores.pl, library_desk.pl), and asked for the clauses `row/1`, `constraint/2` and `objective/2`. Only the full task is available, since the references' tables exist in Prolog for 10 problems only.
- The harness writes the module header on the reply's first line, and blanks out any directive of the reply, so line numbers in messages are the reply's own.
- [export.pl](../bench/export.pl) loads the `.pl` file and collects Prolog's errors and warnings while it loads. Errors stop it; warnings (a singleton variable: a misspelt name) are added to the message of an error that comes later, at run time. Other run-time errors are reported as Prolog prints them.
- `find_one/3,4` in the library now raise the same error as the IR's `FIND`, worded for Prolog: "find_one found no row matching [ann,_,4,d,_]; ...".
- library_desk.pl, the rostering example, was rewritten with the shift's name in each row, as the judge needs, like its `.tm`. The other hand-written rostering models (kitchen, museum, oncall, ward) still lack it: they pass the test suite, but the judge can't map them.

## Run 4: reworded texts, and the Prolog baseline

The same as run 3 for the IR (language.md), on the reworded texts; and the Prolog baseline, full task. gemma4:12b, 5 trials, all 38 problems. Correct models, strict (usable):

| domain | half | IR, constraints | IR, full | Prolog, full |
|---|---|---|---|---|
| rostering | dev | 7/35 (27) | 12/35 (32) | 2/35 (29, 8 unjudgeable) |
| rostering | held-out | 28/40 (32) | 23/40 (27) | 1/40 (31, 10 unjudgeable) |
| scheduling | dev | 49/50 | 43/50 | 42/50 |
| scheduling | held-out | 61/65 | 60/65 | 59/65 |

Requirements equivalent, rostering, full task: IR 277/410 (68%), Prolog 171/410 (42%). Median output: IR 660–860 tokens, Prolog 1,900–2,100; time per attempt about 3 times the IR's.

- **The rewording mattered**: held-out rostering went from 15 to 28 correct (constraints) and 13 to 23 (full); night-security, kitchen and soup-kitchen account for it.
- **Scheduling is the same in both languages** (about 85–95%): a lookup and a comparison read the same either way.
- **Rostering is where the IR pays off**: 35 correct models of 75 in the full task, against 3 in Prolog. 18 Prolog models were unjudgeable, their rows naming no shift. But only 3 of the 42 judgeable ones are correct, so the gap is not the judge's.
- **Prolog's mistakes are Prolog's own** (dev, kitchen): a test inside `for_each` on a variable that isn't in the loop's element, so it is never bound (`Day \== fri` always holds, and Vic gets no shift); `for_each(dinner-People, Totals, ...)`, a fixed pattern unified with every member; and totals grouped by meal instead of by shift. The IR rules out the first two by construction: `WHERE` and `MUSTBE` see every column of their rows, and loops have no patterns.

## Rostering cycles (after run 4)

Quick cycles on the 15 rostering problems only, 2 trials, both tasks (60 attempts each), changing the language, its messages and language.md between them. All rostering problems were looked at, so the held-out half no longer is one: new problems are needed for a fair test. Readable failures: `python -m bench.wrong RUN ...`. The runs' results and transcripts are in `experiments/experiment-4/results/` (not versioned).

| | correct (strict) | dev, constraints | held-out, constraints | dev, full | held-out, full |
|---|---|---|---|---|---|
| run 4 (rates) | 47% | 20% | 70% | 34% | 58% |
| cycle 1 | 40/60 | 6/14 | 12/16 | 12/14 | 10/16 |
| cycle 2 | 46/60 | 9/14 | 11/16 | 12/14 | 14/16 |
| cycle 3 | 48/60 | 7/14 | 14/16 | 12/14 | 15/16 |
| cycle 4, thinking on | 53/60 | 11/14 | 16/16 | 13/14 | 13/16 |

- **Before cycle 1**: `.ir` became `.tm`, `FINDONE` became `FIND`; errors for a row name reused inside a `SUM` and for a column compared with itself; language.md's idioms name rows after their subject, use `x` inside aggregates, teach "only" with `WHERE` and `= 0` rather than `IMPLIES`, and add "someone of a kind, per group".
- **Before cycle 2**: `LET name = e`; errors for `FIND n IN SUM(...)` (pointing to `LET`), for `<` on names, and for a row named after a value it doesn't pick (`FOREACH jo ... WHERE jo.Part <> afternoon`); idioms for different numbers per group and one group's total; a table rule for facts that go with a thing (a person's role).
- **Before cycle 3**: after `FOREACH n IN SUM(e FOR x IN t BY x.C)`, `x.C` is the group's value of the `BY` column, and a `WHERE` after the `SUM` picks groups (what gemma kept writing for call-center's "three on Monday and Friday, two on the other days"); language.md asks to copy each requirement's text above its block.
- **What is left** is mostly semantic slips: a qualifier dropped ("every *dinner* needs a chef": counted on every shift), a subject borrowed from another requirement ("nobody" becomes Gil), a total over all dinners instead of each; "two nights in a row" read as one per night.
- **Cycle 4** is cycle 3 with gemma's thinking on (`--think on`): 88% correct, at about 8 times the time (50–90 s per attempt) and 5,000–8,000 output tokens. The 7 failures are two problems: kitchen 1 ("Dinners need at least three cooks") totalled over all dinners at once rather than each dinner (4), and call-center (3), where the requirement's comment replaced the `CONSTRAINT 1` line, so the loop was read as part of the table. That now has its own message; the current language puts the requirement text in the `CONSTRAINT` line itself.
- **Arithmetic and order on names** (`r.Shift + 1`, `d.Day < Wed`): 26 of 330 rostering attempts in run 4 and cycles 1–3 met the error, and 8 still failed on it at the end, 7 of them in the constraints task, where the table is given and some reference tables (museum, call-center, kitchen) don't number their days, against language.md's own rule.

## New domains: the pilot

Six problems, one per domain, written for the benchmark (problems/<domain>/): assignment (translators), packing (vans), routing (courier), job shop (workshop), inventory (cakes), facility location (warehouses). Their gold is a Python module each (bench/gold/<domain>/<id>.py, plain CPMpy), judged by meaning ([bench/meaning.py](../bench/meaning.py)): each gold module gives a canonical form of a plan (the set of (translator, document) pairs, the shops in visiting order, the start of each step...) and a decoder that reads it off a tablemate model's rows, whatever the table's shape. The judge enumerates the canonical plans of the model and of gold and compares them: all plans, the optimal ones, the answer; the wrong requirements are found by leaving each out in turn. Its tests mutate the references (a requirement left out, a bound off by one, a wrong objective).

Only three of the six can be written in the language as it is (references in models/assignment, jobshop, inventory, judged right); `MAX(e FOR x IN t)` was added for the job shop's makespan. Packing ("as few vans as possible"), routing (the length of a tour) and facility location (which sites are open) need a decision about a second kind of thing (a van, a site, a leg), or conditions counted as numbers.

First run, gemma4:12b, full task, 2 trials, no worked example of the domain (only language.md): 0 of 12 correct, 1 usable. Its tables show what it reaches for:
- **two tables** (sites with `Open`, site-store pairs with `Served`), and a chosen column per row for stock in the inventory;
- **chosen names**: `CHOOSE AssignedVan IN (Van1, Van2, Van3)`, or `IN VanList`;
- **a named list (then `SET`, now `DEFINE`) as a column's domain**: `GIVEN Shop IN locations`;
- data per row as separate columns (`GIVEN Duration IN (3, 2, 2, ...)`), which the cross product turns into nonsense: language.md has no example of a table with data per row;
- `FOREACH n IN SUM(...)` without `BY` for a single total.

### The problem set for the new domains

Each new domain now has four problems, split before any change to the language ([bench/split.json](../bench/split.json)):

| domain | dev | held-out |
|---|---|---|
| assignment | translators, labs (capacities, clashes, a rating to maximise) | projects, projects-crowded (no plan) |
| packing | vans, suitcases (the heavier suitcase as light as possible) | freezer, freezer-small (no plan) |
| routing | courier, robot (no plan; "right after") | sights (an open walk, Hotel to Station), sights-park |
| job shop | workshop, printshop (no plan) | laundry (three machines, routes of different lengths), laundry-shirts |
| inventory | cakes, paint (initial stock, holding costs) | icecream, icecream-heatwave (no plan) |
| facility | warehouses, clinics (no plan; travel limits) | depots (capacities in tonnes), depots-shared |

The dev half is the pilot's problem (already inspected) and one more; the held-out half is a problem and its near-duplicate variant. Each half has three problems without a plan. Every gold was checked by hand for its optimum, and by enumeration for its minimal conflicts. The route, step and pair decoders are shared in [meaning.py](../bench/meaning.py) (`route`, `steps`, `pairs`, `values`). The job shops' plans can't be enumerated without their deadline (or, in the laundry, the order of steps), so a model wrong only there is reported wrong as a whole, without naming the requirement.

### Building what the model assumes: dev runs

gemma4:12b, full task, the 12 dev problems of the new domains, 2 trials each (24 attempts per run). Each run used a frozen copy of the code, so that changes made during a run didn't leak into it. Correct models, strict (usable models in parentheses):

| run | assignment | facility | inventory | job shop | packing | routing | total | requirements equivalent |
|---|---|---|---|---|---|---|---|---|
| baseline (the language as after the pilot) | 2 (2) | 0 (0) | 1 (2) | 1 (1) | 0 (0) | 0 (0) | 4 (5) | 17/108 |
| + quick wins: `FOREACH` over one total, `GIVEN Col IN define`, data per row in language.md | 2 (3) | 0 (1) | 0 (0) | 1 (2) | 0 (2) | 0 (0) | 3 (8) | 21/108 |
| + chosen names, chosen tests in `SUM`/`COUNT`, `BY` a chosen column | 2 (2) | 0 (1) | 2 (2) | 2 (3) | 0 (2) | 0 (1) | 6 (11) | 28/108 |
| + several tables | 1 (2) | 0 (0) | 0 (1) | 3 (3) | 0 (1) | 0 (0) | 4 (7) | 25/108 |

- At 24 attempts the differences are within the noise (about ±4). Usable models went from 5 to 7–11; correct ones didn't move. No packing, facility or routing model was correct in any run.
- What stops the models now, from the last run's final errors (`python -m bench.wrong bench/results/s4-dev --all`):
  - **a lookup through a chosen value** (3 of 20 failures): `FOREACH b IN boxes FIND v IN vans WHERE v.Van = b.Van`, the van a box is in. FIND picks rows on given values only; this would be CLP(FD)'s `element`;
  - **a constraint that isn't a requirement**: "use as few vans as possible" needs the vans' `Hired` linked to the boxes, and gemma puts that link in a `CONSTRAINT 5` the request doesn't have (the harness rejects it as an extra number). The reference puts it in requirement 2 (`<= 35 * van.Used`), which gemma doesn't think of;
  - a row name reused in a nested loop (3); a table's columns followed by statements with no `CONSTRAINT` line (2); conditions used as numbers (`w.Open * (w.Site = Avon) * 10`); routing tables that need positions and lookups (`FOREACH s IN 0..5 SUM(...)`);
  - `DEFINE x IN (...)` and `DEFINE x = Blue` (2): now read.
- The judge crashed on a model whose objective is a constant; fixed, with a test.

### Flexibility (December 14)

The language now accepts more forms with a single meaning ([tutorial.md](tutorial.md)); language.md still teaches one per idiom, with two new ones (counting the groups that meet a condition, and a thing's own row found through a chosen value). Same protocol as above:

| run | assignment | facility | inventory | job shop | packing | routing | total | requirements equivalent |
|---|---|---|---|---|---|---|---|---|
| + several tables (above) | 1 (2) | 0 (0) | 0 (1) | 3 (3) | 0 (1) | 0 (0) | 4 (7) | 25/108 |
| + flexibility | 2 (3) | 2 (3) | 0 (1) | 2 (3) | 2 (3) | 0 (1) | 8 (14) | 44/108 |
| + strict tuple joins, nested tuples, pair aggregates and missing-domain diagnostic | 3 (3) | 1 (1) | 0 (3) | 3 (3) | 2 (4) | 0 (0) | 9 (14) | 48/108 |

- The flexibility run was the first with correct packing and facility models; equivalent requirements nearly doubled. The next run's 9 versus 8 correct is within the noise, not evidence of improvement. Three inventory attempts were usable but unjudgeable: the cakes tables lacked one row per day, and paint included an extra initial week not recognized by the decoder.
- After fixing the inventory decoder to select the decision table and recognize numeric day indices, the two saved cakes models re-judge as strictly correct. The saved paint model has the right plans and answer but lacks the required constraint 2 block, so is not strictly correct. This is a retrospective re-evaluation, not the original run's score; the decoder still rejects ambiguous decision tables.
- The `KNOWN`/`UNKNOWN` and quoted-requirement prompt (`known-dev`, same 24-attempt protocol, with the fixed decoder) gave **8/24 strict**, 13 usable, 47/108 requirements and no unjudgeable attempts. Pair-dev's original 9/24 included two cakes models that now re-judge strictly correct; neither comparison supports a firm conclusion from this small sample. The four routing attempts still failed; the two suitcase attempts invented a Blue carry-on. Results and failures: `bench/results/known-dev` and `bench/results/known-dev-wrong.md`.
- What the flexibility run's failures reached for (`python -m bench.wrong bench/results/flex-dev --all`); the first four are now implemented:
  - **several tuple lists sharing a key**: `GIVEN (Week, Num) IN (...)`, `GIVEN (Week, Sale) IN (...)`, `GIVEN (Week, Cost) IN (...)` in one table, meaning one row per week;
  - **nested tuples**: `((Dock, Lab), 30)` for `(Dock, Lab, 30)`;
  - an aggregate over two tables at once (`SUM(x.Qty * y.Price FOR x IN orders, y IN prices WHERE x.Num = y.Num)`), a join;
  - `CHOOSE TravelTime` with no domain (needs its own message);
  - as before: a row name reused in a nested loop, `FIND` matching several rows, "the previous day" of the first day (`0 is not a value of Day`), `IF ... THEN`.

## Problems from the collections (December 16)

The language has changed a lot since these runs, and the problem set was small and partly inspected. [`bench/collect.py`](../bench/collect.py) adds problems from published collections, downloaded to `collections/` (not versioned), from two sources:
- **text2zinc**, which already gathers and de-duplicates NL4OPT, MAMO, IndustryOR, NLP4LP, ComplexOR, CSPLib and hakank's MiniZinc models (LLMOPT and Chain-of-Experts repackage the same sets; learn2zinc has no answers);
- **OptMATH** (1.7 GB, 201,071 problems), synthetic: each problem comes with a gurobipy model and its optimal value. Many differ only in their numbers, so one problem per template is kept. Texts that state their own formulation (its variables, "binary variables \( x[i,j] \)") are left out: they give the model away.

How they enter:
- **Text verbatim.** A problem's text is the collection's own. For text2zinc's curated sources, whose numbers are in a MiniZinc data file (or inline in the model), each parameter follows as the collection defines it: `- Demand of each customer (Demand): 100, 80, ...`. The requirements are not numbered: the model labels its constraints in the request's words.
- **Judged by the answer.** Gold is the collection's optimal value only (`bench/gold/<domain>/<id>.json`). A model is correct when it runs and its plan has that value, with the right sense; its requirements and its plan can't be checked. The report keeps these apart ("judged by: answer").
- **Filtered**: an integer optimum, integer data, whole-number decisions (no float or continuous variables, or a text that says so), at most 450 words (350 for OptMATH) and numbers up to 100,000.
- **Read, and re-solved.** 177 candidates were read for whether the text alone states every number the optimum needs and is well posed, and each optimum was re-solved with an independent CPMpy model. 111 passed. Most of the others lack data (in the MiniZinc model but not in the text; OptMATH's "and so on", ranges instead of values, a job shop without its machines). And **12 published optima are wrong or depend on a reading the text doesn't fix**: peaceable queens on 8×8 is 9 (OEIS A250000), not 8; aircraft landing gives 556, not 14915; the water-bucket puzzle needs 7 transfers, not 8; CSPLib's template design reports pressings (418) where the text asks the surplus (97); a resource-constrained schedule ends at 22, not 23, unless time starts at 1; two OptMATH lot-sizing optima are beaten by checked plans (5409 against 5565, 2845 against 2859). So a problem goes in only after it has been read and re-solved; `ACCEPTED` and `REJECTED` in collect.py record each one, with why.
- **The set**: 80 problems, up to 10 a domain: 10 in facility, packing, production and puzzles, 9 rostering, 8 assignment and routing, 6 inventory and scheduling, 3 job shop (OptMATH 48, text2zinc 32). Split alternately into dev (41) and held-out (39) in `bench/split.json`. OptMATH has many more candidates in every domain (174 job shop templates, 198 inventory), to be read the same way.
- **Not known yet**: whether CLP(FD) solves all of them in the harness's time; these have no reference model.

## Baseline on the current language (December 16)

gemma4:12b, full task, dev half of all ten domains, 2 trials (140 attempts; `bench/results/baseline-dev/`), the request as prose, judged by plan and answer:

- **Our own problems (judged by plan): 46/58 correct.** Scheduling 20/20, rostering 12/14, packing 4/4, routing 4/4, assignment and job shop 2/4, inventory and facility 1/4. Scheduling and rostering have a worked example of their own in the prompt and were inspected while tuning the language.
- **The collections' problems (judged by optimal value): 20/82 correct**, and only 23/82 usable: most fail because no model the LLM writes in three rounds runs at all, not because the model reads the problem wrongly. Packing 7/10 and production 6/10 do best; facility, inventory, rostering and routing are 0.
- So the first thing to look at, in the playground, is why the collections' models don't run: their texts are longer and state their data as lists and matrices, which the tables have to absorb.

**Why the collections' models don't run** (17 unusable attempts re-run with their errors printed, nothing stored). Above all, the request's names have spaces: OptMATH calls things `Item 0`, `City 0`, `Hub 0`, and gemma copied them into the tables in 9 of the 17, three rounds in a row, because the column error never said what was wrong. Then: a value alone in brackets (`facilities[x.Source]`, 2); `? :` conditionals and `LET x = 200 WHENEVER ...` (3); fractions and division (`0.5 * x1`, `x1 / 2`); `CONSTRAINT`s left empty for sentences that only give data; two loops over values inside one aggregate (`FOR i IN 1..5 FOR j IN 1..5`, not supported). Each of the first four now has its own message, pointing to what to write (one-word names, `t[Col = v]`, `a * (c) + b * (NOT c)`, scaling); language.md says names are one word. `ALL OF` and `NONE OF` were added at the same time (from a human's attempt at "Jo only works afternoons"). To measure the effect, rerun the dev half.
