# Changelog

Versions follow [Semantic Versioning](https://semver.org/). While the major number is 0 the language is unstable: a minor bump may change the language, a patch bump only fixes or optimizes. The current version lives in the `VERSION` file (`NUMBER DATE`); `make release VERSION=x.y.z` turns the "Unreleased" section into the new version's (see the README, "Version").

## 0.16.1 (2027-01-01)

- Fixed: a requirement that known values settle no longer looks up its rows. `MUSTBE s[Pos = p + 1].V >= s[Pos = p].V + 2 WHENEVER p < 3` had no plan when `Pos` is UNKNOWN, and was an error when it is KNOWN, because there is no row after the last. The same holds for `p = 3 OR ...`, `NOT (p < 3) OR ...` and a row named with `LOCAL`.
- Fixed: a row found by its own chosen value (`stops[Shop = Butcher]`) that the solver leaves without one fails only the test that uses it, as the documentation says, and not the whole requirement.
- Changed: a row that can never be there, `s[Pos = p + 1]` beyond the last value declared for `Pos`, is an error ("found no row for 4") and no longer a model with no plan.

## 0.16.0 (2027-01-01)

- Changed: error messages are shorter. They say what can't be read and where, why if that is certain, and what to write if it can be worked out, and no longer repeat the language's rules or list alternatives: "a column is KNOWN Name IN (...), KNOWN (Name, Name) IN ((...), ...) or UNKNOWN Name IN low..high; this one can't be read at ..." is "this column can't be read at ...".
- Changed: two error messages that misled. `r.Day`, where `Day` is a `LOCAL` or a loop variable and no column, says to write `Day`. A loop variable or `LOCAL` in a list after `IN`, as in `Shift IN (s, later)`, says that the list holds fixed values and shows the tests: `(Shift = s OR Shift = later)`, or with `<>` and `AND` for `NOT IN`.
- New, playground: **View as grid**, above a plan's table with two known columns that tell its rows apart, or three and a 0..1 column. Names go down and numbers across; a 0..1 column is filled squares, or the third column's values where it is 1 (who works on which machine in each shift). Columns that belong to another known column, as shifts to a day, are grouped under it. The choice stays for the next runs.
- New, playground: **Copy as text**, above a plan's table, copies it as it is shown, as rows or as a grid, in lined-up columns (`x` for a filled square, `.` for an empty one, `-` where there is no row), and a block for each group, as a day, one under the other.
- New, playground: **Another best plan?**, by a plan's title, looks for a different plan that is as good, with the solver of the run, and ‹ and › go through those found. It says when there is no other ("This is the only best plan"). With an `ANSWER`, two plans are different only if its tables are. Without a goal it is **Another plan?**
- New: `src/service_main.pl another` and `POST /api/another` give such a plan, and a solve's answer has `values`, the chosen cells in order.
- New, playground: a result says how long the run took: "Best plan · objective 26795 (finished in 31s 598ms)".
- Changed, playground: the panel below the editor keeps its title, its ✕ and its border in sight: only its content scrolls.
- Fixed, playground: **Run** clears the last result at once ("Running…"), where it showed it again until the new one came. A stopped run leaves the panel closed. While a model is solved or a block tested the panel has no ✕, which looked like closing it but stopped the run: that is what Stop is for.
- Faster: models with many loops over a large table, with both solvers. Looking up rows uses an index instead of reading the whole table each time, and a loop no longer copies the table at every turn. A rota of 294 rows is translated for HiGHS in 0.8 s instead of 3.5 s, and its plan checked in 0.3 s instead of 2.5 s; in the playground it takes 5 s instead of 19 s.
- Faster, HiGHS: a `COUNT` or `SUM` used once is written in the constraint that uses it, with no variable of its own, and only the MiniZinc globals that are used are read. MiniZinc loads while the model is translated.

## 0.15.0 (2027-01-01)

- New, benchmark: `--tables-first` in `bench.run` has the LLM decide the tables (in MiniZinc, the data and the variables) in a message before the first model, with the messages of the earlier trials. `--rounds` counts the models only, so `--tables-first --rounds 5` is one message for the tables and up to five models.
- New, benchmark: `--collections` in `bench.run` keeps to the collections' problems, the ones that both languages can be judged on, and `--first-trial` gives the first trial's number, which is its seed.
- New: `MAP(...)` gives each key its value, for a plain list or a matrix: `KNOWN (Worker, Fee) IN MAP(1..3, (40, 65, 30))` is `((1, 40), (2, 65), (3, 30))`, and `KNOWN (Job, Worker, Cost) IN MAP(1..2, 1..3, ((7, 4, 9), (3, 6, 2)))` has a tuple for each pair. The values may be lists, `MAP(1..3, ((2, 3), (1), (2)))`, a `GLOBAL` or a `FILE`, and `GLOBAL Costs = MAP(...)` names the whole, with its keys. `MAP` is now a keyword.
- Changed: `MAP` takes the place of the vector and matrix forms with the values in the header, `KNOWN (Worker IN 1..3, Fee) IN (40, 65, 30)`, which are gone: the parentheses after `KNOWN` have only the columns' names. The LLM's guide teaches tuples only; the playground's assistant is told what a `MAP` is when the user's model has one.
- Changed: a lookup that finds many rows because two lists were written on `KNOWN` lines of their own, `KNOWN Bin IN 0..4` and `KNOWN Capacity IN (100, 100, 100, 100, 100)`, says so, and shows the tuples to write: `KNOWN (Bin, Capacity) IN ((0, 100), (1, 100), (2, 100), ...)`.
- Changed: the LLM's guide says how to write every pair, how to number a plain list and a matrix, and that lists of equal values on two lines are combined too. Its route has the start as first and last stop, as MiniZinc's guide does. Both guides say that a calculated amount, such as a shortage or a stock, isn't kept above 0 by itself.
- Changed: about 35 error messages name the actual slip and show code that works, with the model's own names: `COUNT(t.Id FOR t IN trucks[COUNT(packages[Truck = t.Id]) > 0])` gets `COUNT(COUNT(packages[Truck = t.Id]) > 0 FOR t IN trucks)`, where the advice before led to another error. Among them: `CONTAINS`, `IF` or `WHERE` after a loop, a row used as a value and a value used as a row, a name that is no table, a column called `In`, names mixed with numbers, `None` among numbers, tuples declared twice, a `GLOBAL` given again in an `OBJECTIVE`, a `]` too many, a `LOCAL` that holds a name, and a lookup that finds no row or many (it names the columns left untested). A lookup is shown as it was written, `grid[Row = p.Row].Type`, not as `grid_1.Type`.

## 0.14.2 (2026-12-29)

- New: **Test block** on a `GLOBAL` shows what it is: a list's values, a number (`GLOBAL temp = COUNT(roster[Day = sun, Works = 1])`), or rows of a table (`GLOBAL temp = roster[Day = sun]`). It gives the values still possible with the constraints written above the `GLOBAL`, so moving it up or down shows what each constraint leaves. Nothing is solved, so it is quick, and it works also when there is no plan. A test of a `GLOBAL` showed a sample of every table before.
- New: "Tell me what you understand about this problem" in the playground's assistant, for a request with no model yet. It writes the problem back in words, starting with what the request leaves open; you answer or correct it, and go on to the tables from there.
- Fixed: once in several thousand runs, SWI-Prolog 9.2.9 printed its answer and then never exited, so a run waited for its time limit, and failed (seen as a time-out of `tests/test_answer_minizinc.mjs`). The command lines and the playground's server no longer start its garbage collection thread, which was the cause.

## 0.14.1 (2026-12-29)

- New: the playground says when part of a goal is the same whatever the solver chooses, with its value: `SUM(p.AdditionalCost FOR p IN projects)` is 60 for any choice of consultants, where the cost was meant to depend on them. It is under the editor, with the result and a test, and in the assistant's second look. It is a note, as a goal may add a fixed amount.

## 0.14.0 (2026-12-29)

- New: "Ask for several models" in the playground's assistant. It writes up to five models of the request, each on its own, and they are solved; it stops when three give the same answer. The page says how many agree, shows two models side by side, with their constraints and plans, and puts the one you choose in the editor to review.
- New: the playground says which chosen columns nothing limits: no constraint or goal depends on them, so any value of their range is as good as another. It is with the result, even when the time runs out, and with a test.
- Changed: the note on copied rows names the tuples that a list has more than once, in the place of the advice to write tuples.
- Changed: the assistant's second look at its model starts with what is certain of it: copied rows, columns that nothing limits, and a goal whose best value is 0 or below.
- Fixed: the benchmark's grammar for constrained decoding refused data that starts on the line after `IN` or a `GLOBAL`'s `=`, which the language allows.

## 0.13.0 (2026-12-28)

- New: `n // m`, the division rounded down, and `a ^ n`, a power: `(Seat - 1) // 4 + 1`, `SUM(t.Load) ^ 2`. What follows them is known before the search and positive, as after `%`. `//` rounds down also below 0 (`-7 // 3` is -3), so `n = m * (n // m) + n % m`; `^` comes before a minus (`-2 ^ 2` is -4). They work in requirements, goals, brackets and the ends of ranges, with both solvers and in the judge. `/` stays an error, as `x / 2 <= 20` usually means fractions too; `**` is one that says to write `^`.
- New: the playground's assistant has its slips corrected when they could mean only one thing: another language's way to say it (`a => b`, `==`, `LET`, `COUNT(x FOR x IN t)`, `IF c THEN requirement`), a second `FOREACH` or `FOR` where a comma goes, keywords in lower case, names of several words, a `CONSTRAINT` with only a comment that says why it needs no `MUSTBE` (it becomes a comment). The proposal shows what was corrected, and the assistant is told. What the user writes is never changed, and neither is anything that could mean two things, such as a misspelt name. The corrections are in `src/correct.pl`, and an error of `src/service.pl` has the corrected text.
- Fixed: the error for `COUNT(x FOR x IN t[...])` said that `x` is a number to compare. It now says to write `COUNT(t[...])`.
- Fixed: `DOMAIN(t.Col)` failed with "a fault of tablemate" when `Col` was written alone in parentheses, `KNOWN (Col) IN ((a), (b))` or `KNOWN (Col) IN ROWS (...) OF t`.
- Fixed: the error for `KNOWN (F, C) IN ROWS (f.ID, c.ID) OF facilities f, customers c` spoke of names with spaces. It now shows how to write every pair: `KNOWN F IN DOMAIN(facilities.ID)` and `KNOWN C IN DOMAIN(customers.ID)`.
- New: the playground says when rows of a table are copies of others, as in `KNOWN Bin IN 1..5` with `KNOWN Capacity IN (100, 100, 100, 100, 100)`, which makes 25 rows, not 5: under the editor, with the result, and to the assistant. It is a note, as a model may mean it: `(early, late, late)` for each day.
- Changed: the LLM's guide shows how to write every pair of the things of two tables, a `KNOWN ... IN DOMAIN(t.Col)` on a line each, and no longer has the vector and the matrix, which gemma didn't use. Both stay in the language.
- Changed: gemma has a context of 32k tokens in the place of 16k, in the benchmark and the playground: a long conversation lost the start of its guide.

## 0.12.0 (2026-12-28)

- New: a vector form for known columns, `KNOWN (J IN 1..3, Cost) IN (100, 150, 135)`: one value per value of the first column, in order, `_` for one with no row. The list may be a `GLOBAL` or a `FILE`. The number of values must match, and `KNOWN (J, Cost) IN (100, 150, 135)` is an error that shows the new form. The five reference models whose request gives plain lists use it.
- New: the range of a loop may use the loops and rows before it: `FOREACH i IN 1..n, j IN i + 1..n`, `SUM(... FOR e IN d..d + 2)`. It is empty when its first end is above its last.

## 0.11.0 (2026-12-27)

- Changed: a `CONSTRAINT` has at most one `FOREACH`, with a comma between its loops: `FOREACH day IN Days, part IN Parts`. It applies to every statement after it, and a later loop may use the names before it. A second `FOREACH` is an error, which says how to write it: in the first one, or in a `CONSTRAINT` of its own. The rules for where a loop ended are gone.
- Changed: the loops of an aggregate are separated by a comma too, `SUM(e FOR x IN a, y IN b[...])`, in the place of a second `FOR`, which is now an error.
- Changed: the reference models, the guide and the documents have one `FOREACH` per block. `kitchen` and `kitchen_tight` say one requirement in two constraints, `enough_cooks_at_dinners` and `enough_cooks_at_lunches`, which the judge takes together; `call_center`, `call_center_holiday` and `lifeguards`, where only the number changes with the day, use an `IF`.
- New: `SOLVE goal1 THEN goal2` ranks goals: the best plans for the first and, among those, the best for the second, and so on. Both solvers do it, and the result gives the value of each goal. The goals share the time limit; if it runs out, the values already proven are given, but no plan.

## 0.10.0 (2026-12-27)

- New: `SOLVE goal WITHOUT c1, c2` says which `OBJECTIVE` to solve for, so a model may have several, and which `CONSTRAINT`s to leave out. It is needed only to choose among several goals or to leave something out. What is left out is still checked for mistakes, and every result names it. `SOLVE` and `WITHOUT` are now keywords, and each `OBJECTIVE` has a name of its own.
- Fixed: two reference models were incomplete. `clinics` has its goal, and `projects_crowded` all its requirements and its goal; the judge now accepts every reference.
- Fixed: the judge counts a reference's conflict together with the requirements that its tables make hold, which a conflict never names.

## 0.9.0 (2026-12-27)

- Changed: a `CONSTRAINT` or `OBJECTIVE` has a name in the place of its text in quotes: `CONSTRAINT max_two_a_day`, `OBJECTIVE lowest_cost`. The name is one word, in any case, and each `CONSTRAINT` has its own; it is what "These constraints cannot hold together" shows, and what tells the playground which block a proposal replaces. A `CONSTRAINT` holds all the statements of its requirement, at least one: a requirement that the tables make hold has no block. **Texts in quotes are no longer read**, nor is `part 1/2`: models saved or shared with them need names.
- Changed: the reference models, the guide, the benchmark's and the assistant's instructions, and the documents use names. The judge finds the requirement of each constraint of a reference in `bench/gold/names.json`.

## 0.8.0 (2026-12-27)

- New: a `GLOBAL` may hold the data of a table: tuples, `GLOBAL Batches = ((Soup, 6), (Stew, 5))`, a matrix's rows, or `FILE("batches.csv")`, for `KNOWN (Batch, Litres) IN Batches`. It means the same as written in the table, and is only for a table's known columns: anywhere else, an error says to use the table.
- Changed: the reference models name their data in `GLOBAL`s, before the tables, and so the request's numbers: `GLOBAL max_litres = 16`, then `<= max_litres`. They mean the same as before.
- New: [docs/mzn_tm_comparison.md](docs/mzn_tm_comparison.md), the same things written in MiniZinc and in tablemate, side by side. A test runs every pair of examples and checks that they mean the same.
- docs/language.md and docs/tutorial.md are one page, [docs/language.md](docs/language.md), for people. What the LLM is told, in the benchmark and in the playground, is now [bench/guide_tablemate.md](bench/guide_tablemate.md), with the same text as before; MiniZinc's guide moved beside it, [bench/guide_minizinc.md](bench/guide_minizinc.md).
- Errors: `(IF c THEN a ELSE b ENDIF)` says to leave the `ENDIF` out, and `plan[x].x`, on a table with no `KNOWN` column, to write `plan.x`.
- Fixed: a second `GLOBAL` list with the same name was ignored without a word. It is now an error, as for the other `GLOBAL`s.

## 0.7.0 (2026-12-27)

- New, playground: the assistant proposes the tables first, and only them, after comparing two ways round. You correct them, in the editor or by saying what to change, and "Write the rest of the model" asks for the constraints and the objective. Tables that don't read go back to it with their errors before you see them. In five trials of gemma4:12b on 44 dev problems, models written in these two steps were right 28 times a trial; written at once, 24 in the one trial with the same guide.
- New: brackets take any condition on the row, besides `Col = value`: `seats[Line = 1 OR Kind = Aisle]`, `NOT (...)`, `cells[ABS(X - c.X) + ABS(Y - c.Y) = 1]`, `legs[From <> To]`, `FOR p IN people[p.Age > 17]`, and in a `SUM` or `COUNT` also with another row looked up, `people[towns[Town = p.Town].Far = 1]`. A bare name is the table's column; one that is also a loop, `LOCAL`, `GLOBAL` or value is an error, not a guess. Models that read before mean the same. `WHERE` and `(a, b) <> (c, d)` are errors that show what to write.
- New: `n % m`, the remainder of a division: `COUNT(...) % 2 = 1` for an odd number, `stops[Stop = s.Stop % 6 + 1]` for the next of six places in a circle. `m` is known before the search and positive (a number, a `GLOBAL`, a loop variable, a `KNOWN` column of a row, `COUNT(t)`), or it is an error; the result goes from 0 to `m - 1`, also for a negative `n`. Both solvers and the judge take it. A comment that starts with `%` is an error that says to use `#`.
- Fixed: a number multiplied by itself (`a * a`) could not be solved with HiGHS, nor judged by the benchmark: CLP(FD) writes it as a square.
- Fixed: a loop variable or a `LOCAL` that holds names, used as a number (`Pos = s + 1`, `r.Day = s`, `s IN 1..2`), stopped with an error of Prolog's; it is now explained. And a `LOCAL` that holds a known number can be compared with `<` and `>` in a condition: `LOCAL p = r.Size`, `WHENEVER p > 1` was an error.
- Benchmark: hakank-gardner-sum-square, hakank-clique and hakank-equal-vision are now dev problems, as they have been looked at.
- The guide has a new idiom, values in increasing order: a row per place, numbered, and one statement for all of them. MiniZinc's guide for the benchmark has it too.
- Fixed: a computed known value was never found in a list: `MUSTBE ... WHENEVER r.X + 1 IN (2, 4)` was ignored without a word, and with a range it was an error.
- Fixed: a misspelt name in a comparison with `=` or `<>`, or before `IN`, could be taken for a value, so that the test always or never held, without a word: `MUSTBE ... WHENEVER totl <> 0`, `WHENEVER t <> Redd` with `t IN (Red, Blue)`, `Redd IN r.Skills`, `DOMAIN(jobs[Team <> Redd].Team)`. It is now an error, which suggests the value when it can; so is a column without its row (`WHENEVER Team = Red`), a `GLOBAL` list compared with one value, and two values compared with each other. Comparing a `GLOBAL` of one value with a value (`mode = Fast`), to switch a requirement on or off, works as before.

## 0.6.0 (2026-12-26)

- New, playground: the assistant takes a second look at a whole model it proposes, once it runs: it checks it against the request, and corrects it or leaves it, before you review it. Stop skips it. In a trial on gemma4:12b's saved models it corrected about half of the wrong ones, and spoilt 1 of 60 right ones.
- Fixed: with several tables, a plan could show wrong names. Only the names of the first table with an `UNKNOWN` column were kept, and they were used for every column of that name: a chosen name in another table was printed as its number, or as another table's name, and so was a known number (`Day` 1 as `Mon`). The solver's choices were right, and only their names wrong; the benchmark's judge read the same names, but no saved run was judged by them. A translated model with several tables now has `names(Table, Column, Names)`.
- The guide ([docs/language.md](docs/language.md)) starts from the design of the tables: what the plan says, what is known, what is only calculated, what must hold, and a check for a plan that is too good to be true. New idioms: one thing at a time in an order to choose, what is left from one period to the next, a shortage that costs, a cost for each pair, the rows whose list holds a value; and a table of common mistakes. The playground's assistant is told the same about requirements with no statements. MiniZinc's guide for the benchmark (`bench/minizinc/guide.md`) has the same steps and new idioms. The guide says that lists are never matched by position. Its short examples are now whole `CONSTRAINT` and `OBJECTIVE` blocks: before, a comment stood in for that line, so they gave an error if copied as they were.
- docs/benchmark.md describes the method only: the past runs are no result, and are now in `bench/experiments/` (not versioned).
- Benchmark: `bench.run --task full --grammar` has the LLM write under a grammar of tablemate (`bench/grammar.py`, in llama.cpp's GBNF), so that a reply can't have most syntax errors. It asks the `llama-server` that Ollama runs, since Ollama has no option for a grammar. Over five trials it made no difference: 21.2 of 41 correct, against 21.6 without it.

## 0.5.0 (2026-12-26)

- Changed: `HOLDS` is gone. A requirement that the tables or the objective already cover is a `CONSTRAINT` with no statements, best with a comment that says why; or it is left out. A `TABLE` or `GLOBAL` written inside a `CONSTRAINT` is an error that says where it goes. In the playground such a block is shown with "no statements".
- Changed: all the errors of a model at once, up to 8, in the order of their lines: before, some stopped the reading at the first one (a keyword in lower case, a decimal, an empty block), and one in a statement hid those in the names and columns of the others. What depends on a table or a line with an error isn't checked, and a slip made on several lines is told once.
- Errors that show what to write, with the model's own names: a test in brackets without its column (`t[A = r.A]`), a column inside the brackets (`t[A = a].X`), a column that another table has, a column or a value used without its row, `r.Col[...]`, `(a, b) IN t`, `IN 1`, `FOR` in a `TABLE`, a `GLOBAL` range, lists of different lengths in one column, a column declared twice. An error for a `MUSTBE` with nothing to choose says that it can be left out.
- New: the ends of a range can be computed: `UNKNOWN Amount IN 0..MAX(zones.Demand)`, `UNKNOWN Day IN 1..days` with `GLOBAL days = 6`, `FOREACH d IN 1..days - 1`, and, in conditions and brackets, from a row's values, `cells[X IN c.X - 1..c.X + 1]`. facility/complexor-facility-location uses it.
- New: `(IF c THEN a ELSE b)`, a number that depends on a condition, always with its `ELSE` and in parentheses; `ELSE IF` for several cases. A branch that isn't taken doesn't look for its rows, so `(IF r.Period = 1 THEN 0 ELSE stock[Period = r.Period - 1].Stock)` works. On a small early/late problem it is about 15 times faster than multiplying by the condition. `? :` is still an error, which shows the `IF` to write. `IF`, `THEN` and `ELSE` are now keywords.
- New: a matrix form for known columns, `KNOWN (Facility IN 1..10, Zone IN 1..20, Cost) IN ((80, 94, ...), (139, 33, ...), ...)`: one row of values per value of the first column, one value per value of the second, `_` for a pair with no row. It makes the same table as the tuples. A row that is missing, too short or too long is named in the error. facility/complexor-facility-location and facility/csplib-warehouse-location use it.
- New: `KNOWN (ID, Capacity) IN FILE("data.csv")` reads a table's values from a CSV or TSV file next to the model: tuples, with the columns found by the names in the first line, or a matrix, `KNOWN (A IN 1..2, B IN 1..3, C) IN FILE("costs.csv")`, with or without labels. On the command line only: the playground says that it can't read files yet. `FILE` is now a keyword.
- New: a `FOREACH` may come after a statement of its block. It goes inside the loops before it if it, or what follows, uses their rows; otherwise, or if it takes a loop's name again, it is a loop of its own.
- Fixed: `ROWS (p, c) OF t`, with names that are no columns of `t`, silently made one row of those names. It is now an error that lists `t`'s columns; so is a `ROWS ... OF t[...]` whose tests no row passes.
- Fixed: a range with computed ends was blamed for a mistake elsewhere in its statement ("c.x + 1 is not a number").
- Benchmark: the dev problems again in both languages (docs/benchmark.md): tablemate 20 of 41 correct (17 in the pilot), MiniZinc 25; over five trials, 18.6 and 25.8 on average, and 21.6 for tablemate after the changes to errors and `HOLDS`.
- Fixed: `src/answer.pl` printed nothing for a model with no `CONSTRAINT`.
- A number used as a condition (`IF f.Open THEN`, `WHENEVER r.Works`) is an error that shows the comparison to write.
- Errors that say what is wrong, from gemma's replies in the benchmark's pilot: a condition or another table's rows inside brackets, `Col IN t[...]`, a range with a name or an expression, `t.Col` or `DOMAIN(t)` for a column's values, `ROWS` before written values, `SUM` of a condition, a comma between an aggregate's sources, a `MUSTBE` with no comparison, `==`, `%`, `IMPLIES`, `UNKNOWN` in a `CONSTRAINT`, a test on a column of lists, a lookup with no row for a value. Any other statement or column that can't be read is quoted with the place where the reading stopped.

## 0.4.1 (2026-12-22)

- New, playground: a second solver, chosen by **Run**: HiGHS, a mixed-integer solver, through MiniZinc, in the browser. It suits problems that are mostly sums and costs, which CLP(FD) can be too slow for: facility/complexor-facility-location, with no answer in 60 s before, takes about 2 s. CLP(FD) stays the default, and **Test block** and the assistant use it. The plan is checked against every constraint in Prolog. It needs `npm install --prefix web` (`make deps`); the static build has it, and grows from about 5 to 27 MB (the solver is fetched only when used).
- New: `node src/answer_minizinc.mjs MODEL.tm...`, the command line of that solver: the best plan or a minimal conflict, as `src/answer.pl` prints it, or as JSON (`--json`), within a time limit (`--seconds`). MiniZinc itself needn't be installed.
- New, benchmark: `--solver minizinc` in `bench.judge` and `bench.run` has HiGHS answer the models, so that a right model isn't counted as wrong because CLP(FD) is too slow for it. CLP(FD) stays the default; the solver is in the run's `config.txt`.
- New, benchmark: `--language minizinc` in `bench.run` has the LLM write MiniZinc instead of tablemate, for the collections' problems, with a guide to it (`bench/minizinc/guide.md`), the same solver and the same judge. Five references are translated, in `bench/minizinc/`; `bench.judge` takes `.mzn` files.
- New, benchmark: `--keep` in `bench.run` keeps the LLM's replies and the errors sent back, for the dev problems.
- Fixed, benchmark: `bench/split.json` had the old names of 22 renamed problems, so `--split` skipped them. routing/nlp4lp-traveling-salesman-problem is now nlp4lp-traveling-salesman. `bench/collect.py` has the new names too, and `--write` keeps each problem in its half.
- Fixed, benchmark: a model with lists in its cells couldn't be judged ("Type error: `atom' expected"). When CLP(FD) ran out of time, the best plan so far could be taken for the best one, or "no plan" reported; it is now no answer.
- Fixed: facility/complexor-facility-location had each facility supply every customer zone (`Amount IN 1..144`, now `0..144`).
- A comma before a closing parenthesis, `(2,)`, read in 0.4.0, is an error again, which shows what to write: a list of one is `(2)`.
- `docs/language.md` (the LLM's prompt): a new idiom, "At most one, or none": a table of the allowed pairs, with a 0..1 choice. The tutorial says what to watch for with a `None` among a column's names.
- Fixed: a lookup through a chosen value (`trucks[Truck = p.Truck].Size`) ruled out the values with no row in the table, wherever it was used, so `MUSTBE trucks[Truck = p.Truck].Size >= 2 WHENEVER p.Truck <> None` never let `p.Truck` be `None`. Now only the test that uses the missing row fails.
- Changed: such a lookup in a sum, a `MAX` or `MIN`, or an objective is an error if a value that the solver can choose has no row; it was ruled out silently. Give the table a row for it, or leave it out with `FOR x IN t[Col <> None]`.

## 0.4.0 (2026-12-22)

- New: lists in the cells of a `KNOWN` column, `KNOWN (Area, Need, Sites) IN ((1, 2, (A, B, C)), (2, 1, (B)))`, used after `IN` or `NOT IN`: `COUNT(sites[Site IN a.Sites, Open = 1]) >= a.Need`, `MUSTBE p.Car IN p.Likes`. An inner tuple is a list when the tuple has one item per column; otherwise it only groups values, as before.
- New: `KNOWN` or `UNKNOWN Col IN DOMAIN(t[...].Col2)`, the values of a known column of another table. That table, or the one that `ROWS ... OF t` reads, may now come after.
- Fixed: a table with one column from another's rows, `KNOWN (From) IN ROWS (From) OF legs`, failed without an error.
- A comma before a closing parenthesis is read, in tuples and their lists: `(2,)`.
- Errors in a `TABLE`'s columns say what is wrong: a missing comma and where, an unmatched parenthesis, `=` for `IN`, names or tuples without their parentheses, quotes, a tuple with too few or too many values (shown). An unmatched parenthesis or bracket in a statement is named too.
- `docs/language.md` (the LLM's prompt): a new idiom, "The same sentence for many things".
- Playground: a button in the assistant's empty chat asks for the model of the problem in the editor.

## 0.3.0 (2026-12-22)

- Fixed: in the brackets of a `SUM` or `COUNT`, a loop's value with no row in the table counts as nothing, where it was an error ("0 is not a value of Participant"): `MUSTBE ... WHENEVER COUNT(interest[Participant = p, Car = c]) = 0` works for a participant with no interests. A name that no table has, a value written in the brackets, and a loop none of whose values is in the column are still errors.
- The error for `x IN DOMAIN(...)` or `x NOT IN DOMAIN(...)` in a condition shows the `COUNT` to write instead.
- New: `Col IN DOMAIN(t[...].Col2)` and `NOT IN DOMAIN(...)` in a lookup's brackets, where the `DOMAIN`'s own tests may use loop variables and known columns of rows: `COUNT(facilities[ID IN DOMAIN(serves[Region = r.Region].Facility), Active = 1]) >= r.Required`. Lists that differ from row to row go in a table of pairs.
- Fixed: a block that the translator failed on without an error was left out, and the model solved without it; it is now an error.
- New references: assignment/optmath-172115, facility/optmath-154767.
- Playground: **Run** becomes **Stop** while a model runs, and **Test block** becomes **Stop test**. Stopping, or opening another model, ends the solver at once: the server kills its `swipl` when the page drops the request, the static build restarts its worker.
- Fixed: the 60 s limit didn't hold for a model with an objective. CLP(FD)'s optimization catches the time-out itself: with no plan found yet, the search went on for a conflict with no limit; with one found, that plan was shown as the best one, even if it wasn't. Both now give "no answer in time".
- Fixed, static build: a check made during a long run could end the run after 20 s; calls to the solver now wait for each other.

## 0.2.0 (2026-12-21)

Language changes; models written before them need updating, those in saved playgrounds and share links included:

- `ATMOST n OF`, `ATLEAST n OF`, `EXACTLY n OF`, `ALL OF` and `NONE OF` are gone. Count instead, for a column of any kind: `COUNT(t[..., Works = 1]) <= n`, `= 0` for none, `COUNT(t[..., Works = 0]) = 0` for all. `SUM(t[...].Works)` still works, and both are solved the same way.
- `OBJECTIVE "the goal's text"`: the text is required, as for a `CONSTRAINT`. It is shown with the best plan's value (playground, `answer.pl`), and the service returns it as `objective_text`.
- New: `ABS(e)`, the absolute value.
- New: `ALLDIFFERENT(t[...].Col)`, a condition: the rows a lookup picks have different values of a chosen column.
- A requirement or a goal made only of aggregates of known values is an error: `COUNT(roster[Day = d]) >= 3`, with `Works = 1` forgotten, counted the rows, chosen or not, and was accepted without requiring anything.
- The error for `IF`/`THEN` and `? :` also points to `(c) * a` and `MAX(0, ...)`.
- The models, the docs and the VS Code grammar follow; models are indented by 4 spaces and use `<>` only (`!=` is still read as `<>`).

Also:

- Fixed: a lookup used as a value (`t[...].Col`) could get the hidden name of a row the model names. With rows called `aircraft_0`, `aircraft_1` in a table `aircraft`, `MUSTBE aircraft[Name = aircraft_1].X >= ... WHENEVER aircraft[Name = aircraft_0].Order = 1` failed with "aircraft_1 is a row" (the condition's lookup had taken `aircraft_1`). Lookup rows now skip any name the model uses, in any case.
- `docs/language.md` (the LLM's prompt): a new idiom, "A cost only past a limit", with `MAX(0, ...)` for early/late penalties and `ABS(e)` for a distance either way.

## 0.1.1 (2026-12-18)

- The first tagged version (release), with updated Playground palette and versioning.

## 0.1.0 (2026-12-18)

- The first version: the tablemate language (`docs/language.md`), translated to SWI-Prolog's CLP(FD) by `src/ir.pl` and solved with the library `src/tablemate.pl`; the reference models in `models/`; the benchmark in `bench/`; the playground (`web/`, with an optional local assistant) and its static build, published at https://tablemate-dev.github.io/tm/; the VS Code extension (`tools/vscode-tablemate`).
