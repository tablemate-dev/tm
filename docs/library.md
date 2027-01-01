# The library, and how tablemate is translated into it

The [tablemate library](../src/tablemate.pl) models problems as tables over SWI-Prolog's CLP(FD). This page shows how a tablemate model is translated into it and checked, how a problem is written with the library directly, how the library grew one problem at a time, and what that showed. The language itself is in [language.md](language.md).

## From a tablemate model to the library

[`src/ir.pl`](../src/ir.pl) translates a `.tm` model in three steps:
1. It reads the file as one list of tokens, splits it into blocks and statements at their keywords, and parses each statement with a DCG.
2. It checks the model against its tables.
3. It generates `row/1`, `constraint/2` and `objective/2` clauses, printed as ordinary Prolog and loaded the usual way, through the same `for_each` scoping as the hand-written models (below).

`swipl src/translate.pl models/rostering/ward.tm` shows the result. "Nobody can work a night shift and then the next day shift", written as

```
FOREACH night IN roster[Part = night, Day < 3]
MUSTBE night.Works + roster[Nurse = night.Nurse, Day = night.Day + 1, Part = day].Works <= 1
```

becomes (columns `Nurse, Shift, Day, Part, Works`; layout tidied)

```prolog
constraint('Nobody can work a night shift and then the next day shift.', Rows) :-
    find_all([Night_Nurse, Night_Shift, Night_Day, night, Night_Works], Rows,
             [Night_Nurse, Night_Shift, Night_Day, night, Night_Works], Night_Day<3, List),
    for_each([Night_Nurse, Night_Shift, Night_Day, night, Night_Works], List,
             (Roster_1_Day is Night_Day+1,
              find_one([Night_Nurse, Roster_1_Shift, Roster_1_Day, day, Roster_1_Works], Rows,
                       [Night_Nurse, Roster_1_Shift, Roster_1_Day, day, Roster_1_Works], true,
                       'line 23: roster[Nurse = night.Nurse, Day = night.Day + 1, Part = day]'),
              Night_Works+Roster_1_Works#=<1)).
```

Because a model says which columns are known and which unknown, the translator decides what a person writing Prolog has to decide:
- `night.Day + 1` is computed (`is`), while `night.Works + ... <= 1` becomes a constraint (`#=<`);
- an equality in a lookup becomes part of the pattern, other tests on known columns become `find_all/5`'s condition;
- a test on an unknown column inside an aggregate makes each row count only when it holds (`sum_when/3`), and a lookup keyed by an unknown value becomes `lookup_row/4` or `chosen_row/6`.

**Errors** come with their line and what to write instead, worded for feeding back to an LLM. All of them are reported at once (up to 8), so they can be fixed in one round; what depends on a table or a line with an error isn't checked. Some examples:

```
line 5: Cookin is not a value of Chore (did you mean Cooking?); its values are Laundry, Dishes, Shopping, Cooking
line 6: the table chores has no column Date; its columns are Chore, Day
line 4: MINIMIZE and MAXIMIZE go in the OBJECTIVE, not in a CONSTRAINT
line 9: cannot read `IF c.Chore = Cooking THEN ...`: an IF is a value, not a statement: write MUSTBE
        requirement WHENEVER condition
line 6: this MUSTBE tests only KNOWN values, so there is nothing to choose: to pick rows, put the test in the
        brackets of FOREACH
line 5: r1.Shift is a name, not a number: to relate rows in order, give the table a numbered column
line 13: roster[Nurse = r.Nurse, Day = r.Day + 1, Part = day] found no row for Ann, 4, day. If some rows have
        none, leave them out of the loop, or take the SUM, which is then 0
```

The last one is found while the model runs: a lookup used as one value raises it, with its line (the label in `find_one/5` above), when it finds no row or several. Old forms (`FIND`, `WHERE`, `BY`, `IMPLIES`) and lower-case keywords are errors that say what to write.

**Tests.** [`tests/tablemate_tests.pl`](../tests/tablemate_tests.pl) loads the 10 models written both ways, `.tm` and `.pl`, and checks each against the same outcomes (below); it also checks that each model's constraints match its text's requirements (a `.tm`'s by [`bench/gold/names.json`](../bench/gold/names.json)), that the error messages are produced, and that a constraint written on one line or several gives the same Prolog. The other `.tm` models are checked against gold by the benchmark's judge ([benchmark.md](benchmark.md)).

**How the language came about.** The first 10 problems were written in tablemate before the translator existed, which showed what the grammar needed beyond the first sketch: given columns that take their values together (kitchen has no Sunday dinner), named lists (ward's seniors), arithmetic on given values (`Week = this.Week + 1`), `NOT IN` ("no *other* service"), a requirement that holds by the table's design (now a `CONSTRAINT` with no statements), and aggregates both as values and as lists to loop over. In the library these needed `find_one/4`, `sum_of/2`, `group_counts/2`, and expressions in `totals/2`. Later changes came from LLM runs ([benchmark.md](benchmark.md)) and from the web UI ([handover.md](../handover.md)); old forms are dropped, with an error, rather than kept as alternatives.

## How a problem is written in Prolog

A model is a module. It defines the rows of one table, with given columns and chosen ones (a domain), and a clause per numbered constraint, using the same numbers as the text:

```prolog
:- module(oncall, []).
:- use_module('../../src/tablemate').
:- use_module(library(clpfd)).

source('../../problems/rostering/oncall.txt').

% One row per engineer and week: [Engineer, Week, OnCall], OnCall is 1 if the engineer is on call.
row([Engineer, Week, OnCall]) :-
    member(Engineer, [ola, pia, quin, raj]),
    between(1, 4, Week),
    OnCall in 0..1.

% 1. Exactly one engineer is on call each week.
constraint(1, Rows) :-
    find_all(Week-OnCall, Rows, [_, Week, OnCall], Pairs),
    totals(Pairs, Weeks),
    for_each(_-Engineers, Weeks, Engineers #= 1).

% 2. Nobody is on call two weeks in a row.
constraint(2, Rows) :-
    find_all([Engineer, Week, OnCall], Rows, [Engineer, Week, OnCall], Week < 4, Rows1),
    for_each([Engineer, Week, This], Rows1, (
        Next is Week + 1,
        find_one(Following, Rows, [Engineer, Next, Following]),
        This + Following #=< 1
    )).
...
% Objective: Quin should be on call as little as possible.
objective(minimize(Weeks), Rows) :-
    find_all(OnCall, Rows, [quin, _, OnCall], Quin),
    sum(Quin, #=, Weeks).
```

Solving, in [`src/tablemate.pl`](../src/tablemate.pl):

| | |
|---|---|
| `plan(P, Rows)` | a plan meeting every constraint, the best for the objective if there is one |
| `plans(P, Rows)`, `count_plans(P, N)` | every plan (the objective is ignored) |
| `conflict(P, Ns)` | a minimal set of constraints that cannot hold together, by deletion; fails if there is a plan |
| `answer(P)` | prints the plan, or the conflict with the texts of its requirements, read from `source/1` |
| `feasible(P, Ns)`, `objective_value(P, Rows, V)`, `rows(P, Rows)`, `constraint_numbers(P, Ns)` | the pieces those are made of |
| `rules_out(P, Result)` | whether the constraints translated with `reify(Labels)` (`ir_prolog/3`; their `MUSTBE`s become `holds_when/1`, which reifies and records them) rule out a plan every other constraint allows: `true`, `false` (they add nothing) or `unknown` |

The table:

| | |
|---|---|
| `find_all(E, Rows, Pattern, Es)` | `E` for every row matching `Pattern`. Matching never binds a chosen value, so a pattern selects on given columns only. |
| `find_all(E, Rows, Pattern, Condition, Es)` | also meeting `Condition`, a test on given values (`Day \== fri`, `senior(Nurse)`) |
| `find_all_pairs(E, Rows, First, Second, Condition, Es)` | `E` for every ordered pair matching both patterns and the given-value test; shared chosen variables remain shared |
| `find_one(E, Rows, Pattern[, Condition])` | the only matching row; an error if there isn't exactly one |
| `for_each(E, List, Goal)` | `Goal` for every member, as a for loop (below) |
| `group_by(Pairs, Groups)` | `Key-Values` groups of `Key-Value` pairs |
| `totals(Pairs, KeyTotals)` | `Key-Total`, with `Total` the sum of the expressions of `Key` (a *sum per*) |
| `counts(Vars, ValueCounts)` | `Value-Count`, with `Count` how many of `Vars` equal `Value` (a *count per value*) |
| `group_counts(Pairs, Counts)` | `counts/2` within each group of `Key-Var` pairs |
| `sum_of(Es, Sum)`, `max_of(Es, Max)`, `min_of(Es, Min)` | of a list of expressions |
| `all_different_when(Values, Holds)` | whether chosen values are all different, as 1 or 0: an `ALLDIFFERENT` inside a larger condition (on its own it is CLP(FD)'s `all_distinct/1`) |
| `sum_when(Items, Outer, Sum)`, `totals_when(Items, Outer, Values, KeyTotals)` | sums over rows that count only when a condition on chosen values holds, or grouped by a chosen column (what the translator generates for a test on an unknown column in a `SUM`/`COUNT` lookup) |
| `lookup_row(Matching, Keys, Context, Row)`, `lookup_row(Matching, Keys, Context, NameCols, Row, Found)`, `chosen_row(Matching, Template, Condition, Context, NameCols, Row)`, `chosen_row(Matching, Template, Condition, Context, NameCols, Row, Found)` | the row a chosen value points to (`trucks[Truck = p.Truck]`), which must exist, or may be missing with `Found` 0; or the one row whose chosen column passes a test (`stops[Shop = Baker]`) |
| `map_items(V, Values, Item, Items)` | the terms of an aggregate over values, each with its own lookups (`SUM(... FOR i IN 1..4)`) |

Everything else is plain CLP(FD): `#=`, `#<`, `ins`, `sum/3`, `all_distinct/1`.

Translated models use the constraints' names as their identifiers, and a conflict reports those names; hand-written Prolog models use numbers. A `.tm`'s `SOLVE` is applied by the translator: the module has only the chosen objective, or the ranked ones as clauses of `objective/2` in their order, and the constraints in use, and `left_out/1` names the others.

**`for_each/3` scopes variables like a for loop.** The original sketch renamed every variable of the goal, which was the reason a `find_all` nested in it lost its constraints. The fix found during the review renamed only the element. That shared every other variable, including temporaries like `Next` above, so a model had to move them into helper predicates. Now, when a model's clause is loaded, each `for_each` called as a goal is rewritten:
- variables that also occur elsewhere in the clause (`Rows`) are shared across iterations;
- the element's variables, and those that occur only inside the loop (`Next`, `Following`), are new at each iteration.

This is the scoping a reader expects, and the one SWI's `yall` lambdas get when they are compiled. Nested loops work, and an inner loop sees the outer element. A `for_each` called dynamically, from the toplevel or through `call/1`, can't see its clause. It falls back to renaming only the element.

## The problems, one at a time

Each model was written with the library as it was, then run against the problem's known outcome (below). Additions were made only when the problem couldn't be written without them.

| model | what it needed | added to the library |
|---|---|---|
| [scheduling/chores](../models/scheduling/chores.pl) | numbered constraints, an objective; "the day of the cooking" | `constraint/2`, `objective/2`, `plan/2`, `conflict/2`, `answer/1` (the original sketch had one `constraints/2` and no objective); `find_one/3` |
| [scheduling/release_tight](../models/scheduling/release_tight.pl) | a loop with a variable per iteration ("before Auth **and** Billing"); a conflict | clause-level scoping of `for_each/3` |
| [scheduling/conference](../models/scheduling/conference.pl) | | |
| [scheduling/cloud_migration](../models/scheduling/cloud_migration.pl) | "no **other** service", nested loops | `find_all/5` (a condition on given columns) |
| [rostering/kitchen](../models/rostering/kitchen.pl) | staff per shift, shifts per cook, "spread the work evenly" | `totals/2`, `max_of/2` (and `min_of/2`) |
| [rostering/museum](../models/rostering/museum.pl) | per day and per shift, "only afternoons"; a conflict | |
| [rostering/oncall](../models/rostering/oncall.pl) | "two weeks in a row" | |
| [rostering/ward](../models/rostering/ward.pl) | "a senior nurse" (a fact in the model), "a night and then the next day" | |
| [rostering/nurses](../models/rostering/nurses.pl) | | |
| [rostering/library_desk](../models/rostering/library_desk.pl) | | |

Besides those, two fixes came out of the tests:
- `post/3` and the loop's helper had their list as a later argument, so they left choicepoints; the list is now the first argument.
- `src/answer.pl` answers every model swipl has loaded, since swipl loads leading `.pl` arguments itself rather than passing them on.

### Checked against outcomes computed elsewhere

[`tests/tablemate_tests.pl`](../tests/tablemate_tests.pl) checks each model against its problem's outcome: the optimum and the number of plans, or that the reported conflict is one of the problem's minimal conflicts. Those outcomes were computed with experiment-2's gold engine (CPMpy and OR-Tools, independent of this code). The nurses' count is the one CP-SAT gave in experiment-3. The tests also check that the constraint numbers of each model are those of its text, so none is missing or extra.

| model | outcome | plans |
|---|---|---|
| chores | optimum 2 | 12 |
| release_tight | no plan; conflict {1, 5} (the minimal ones are {1, 5} and {1, 2, 3}) | |
| conference | (no objective) | 34 |
| cloud_migration | optimum 5 | 5 |
| kitchen | optimum 4 | 140 |
| museum | no plan; conflict {1, 2} | |
| oncall | optimum 0 | 15 |
| ward | optimum 3 | 13492 |
| library_desk | optimum 2 | 20 |
| nurses | (no objective) | 5184 |

All agree, for the Prolog models and for the IR ones. Counting ward's 13492 plans takes about a second.

## What I noticed

- **The table's design is where the translation happens.** Splitting each shift name into given columns turns phrases into patterns: `FriDinner` becomes day `fri`, meal `dinner`, and "dinners" is the pattern `[_, _, dinner, _]`. Numbering weeks and days turns "in a row" and "the next day" into `Week + 1`, and "Friday only" into `Day \== fri`. In SQL this took `LIKE` on names; here the translator chooses columns that make the requirements easy to state. Whether an LLM chooses them well is a new question this layout raises.
- **The constraints themselves are short and literal.** Most are a `find_all`/`find_one` followed by one comparison. None needs the negation the SQL convention forced. "Before Auth and Billing" is a loop over `[auth, billing]` with `Core #< Sprint`, as said.
- **Some idioms repeat.** "P and Q never on the same shift" (or always together) appears five times; "exactly / at least / at most N per X" is always a total followed by a loop; the balance objective is always the largest of the totals. tablemate names these operations directly (`COUNT`, `ALLDIFFERENT`, `MAX(COUNT(...) FOR ...)`), so the repetition shrinks there without per-domain helpers.
- **`Day-Part-Works` reads as `(Day-Part)-Works`.** In the Prolog models, composite keys work because `-` associates to the left. That's convenient but easy to misread; tablemate names the columns, `roster[Day = d, Part = p]`.
- **Speed is fine at this size and will not be at larger ones.** SWI's `clpfd` is written in Prolog, with weaker propagation than C-based solvers, and labels without learning. These problems have at most 30 chosen values.

## On SICStus and the MiniZinc Challenge

SICStus's medals ([results](https://www.minizinc.org/challenge/)) are all in the **Fixed** category: gold in 2020, silver in 2022 and 2023, bronze in 2014, 2019, 2021, 2024 and 2025. In that category every solver must follow the search strategy written in the model, so it measures how well the constraints propagate and how fast. That credit goes to SICStus's `clpfd`, which is implemented in C with many global constraints. FlatZinc is only the way the challenge feeds it the problems. In the **Free** category, where solvers choose their own search, the medals go to OR-Tools CP-SAT and PicatSAT, which learn from failures (SAT/LCG) rather than only propagating.

For this project that means:
- **Prolog as the language is not the limit; SWI's `clpfd` is.** The models and the library could move to SICStus's `clpfd` with modest changes. A few predicates are spelled differently (`domain/3` for `ins/2`, `fd_min/2` and `fd_max/2` for `fd_inf/2` and `fd_sup/2`), and the objective goes to `labeling/2` as `minimize/1` rather than `min/1`. They would gain C speed and stronger propagation, but it's commercial.
- **Picat** is free and syntactically close to Prolog. Its SAT back end is the silver medallist in the Free category, so it is the natural next step if speed ever matters and the code is to stay in this family.

## Planned: a library API that mirrors the language

The language is the primary goal and is meant to be solver-independent; the library is what translates and solves for now. Since it may stay the only back end, its API should follow the language. A sketch (since deleted) rewrote the nurses model in Prolog that reads like tablemate: a table declared once with `+` given and `-` chosen columns, `S.day` for columns, `foreach(X in count(S in Schedule by S.nurse), X >= 2)`.

- **Yes to the direction**: the library's API should mirror tablemate's concepts (tables, lookups, FOREACH, SUM/COUNT, MUSTBE), so that generated code reads like the model and the library is easy to maintain.
- **Named columns, without dicts.** Positional patterns were the Prolog baseline's main source of errors, so models name columns: a pattern is the table's name and a list of `Column = Value` pairs, in any order, unnamed columns left free (`tm_find(roster, [nurse = Who, day = 2, works = W])`). Inside, rows stay positional terms: the library turns the pairs into a positional pattern from the column order of `tm_table` (a lookup per column) and matches as `find_all` does now (given columns by value, chosen ones never bound). This is plain ISO Prolog (SWI's dicts are not portable, and can be glitchy), and a misspelt column gets a clear error ("roster has no column dya; its columns are nurse, day, part, works") where a partial dict would just fail.
- **Don't embed tablemate's syntax in Prolog.** `S.day` inside data (`count(S in Schedule by S.day)`) is expanded by SWI before the call, when `S` is still unbound; making it work means compiling those forms at load time, a second translator to maintain beside `ir.pl`. Keep `ir.pl` as the only front end, and make it generate calls to the new API.
- **A `tm_` prefix for everything a model defines or calls** (`tm_source`, `tm_table`, `tm_define`, `tm_constraint`, `tm_objective`, `tm_foreach`, `tm_find`, `tm_count`, `tm_sum`), which also avoids the clashes: `:- table` is SWI's tabling directive, `foreach/2` is in `library(aggregate)`, and `<=` is not a Prolog operator.
- **Problems are data, not modules.** Every fact and clause a model defines takes the problem's id first, so the id is the namespace and several problems can share a file or a session: `tm_source(nurses, Path)`, `tm_table(nurses, Table)`, `tm_define(ward, seniors, [ann, cara])` (a `GLOBAL` list), `tm_constraint(nurses, 2) :- ...`, `tm_objective(nurses, minimize(E)) :- ...`. The library declares these `multifile` and `discontiguous` in `user`; without that, a second file's clauses would redefine the first's. A model defines no other predicate (helpers like `senior/1` would clash across problems: `tm_define` replaces them).
- **Tables with modes, as plain terms**: `tm_table(nurses, schedule(+day in 1..3, +shift in 1..3, -nurse in 1..4))`. `+` is given, `-` is chosen, as in Prolog's mode notation; `in` comes from `clpfd`, and `+day in 1..3` reads as `in(+(day), 1..3)`. Given columns that go together need a form of their own, such as `+(shift, day, part) in [(mond, 1, day), ...]`.
- **The id in heads only.** While posting a problem, the library keeps its id (and its tables' rows, created once per solve) in a backtrackable global, so bodies refer to tables by name alone: `tm_count(schedule, [day, nurse], Counts)`.
- **The requirement's id can be its number or its text**: `tm_constraint(nurses, "Every day, no nurse works more than one shift.") :- ...`, as translated models already do.
- A rewrite touches the translator's code generation, the library, the hand-written `.pl` models and the judge's export (which names cells by row position), with the references as a regression net. Several tables per model, the prerequisite, are in place.

The nurses model, as it might read (a sketch: none of this API exists yet):

```prolog
:- use_module(library(clpfd)).
:- use_module(tablemate).

tm_source(nurses, '../../problems/rostering/nurses.txt').

% One row per day and shift; nurse is the nurse assigned to it.
tm_table(nurses, schedule(+day in 1..3, +shift in 1..3, -nurse in 1..4)).

% 1. Every day, each shift is assigned to a single nurse.
tm_constraint(nurses, 1).                           % holds by the table's design

% 2. Every day, no nurse works more than one shift.
tm_constraint(nurses, 2) :-                         % FOREACH d IN DOMAIN(schedule.Day) FOREACH n IN DOMAIN(schedule.Nurse): COUNT(schedule[Day = d, Nurse = n]) <= 1
    tm_count(schedule, [day, nurse], Counts),
    tm_foreach(N, Counts, N #=< 1).                 % MUSTBE n <= 1

% 3. Each nurse is assigned to at least two shifts during the three-day period.
tm_constraint(nurses, 3) :-
    tm_count(schedule, [nurse], Counts),
    tm_foreach(N, Counts, N #>= 2).
```

and `tm_answer(nurses)` answers it. A loop over rows names its table and the columns it uses, which binds them, so it reads like a `FOREACH` over a lookup (ward's "a night and then the next day"):

```prolog
tm_constraint(ward, 3) :-
    tm_foreach(roster, [nurse = Who, day = Day, part = night, works = Night], Day < 3, (
        Next is Day + 1,
        tm_find(roster, [nurse = Who, day = Next, part = day, works = Morning]),
        Night + Morning #=< 1)).
```
