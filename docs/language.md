# The tablemate language

tablemate states a problem as a **table**. A `KNOWN` column contains facts fixed in advance. An `UNKNOWN` column contains values the solver must determine so that every requirement holds. Each requirement becomes a `CONSTRAINT` block, with a name that says what it requires. A goal becomes the `OBJECTIVE`, with a name too.

This page is the whole language, for people: [a first example](#a-first-example), [how to get from a request to a model](#from-the-request-to-the-model), [the reference](#blocks), [ready-made patterns](#idioms), [several ways to say the same thing](#several-ways-to-say-it), and [common mistakes](#common-mistakes). Any form with a single meaning is accepted, so most things can be written in more than one way. [mzn_tm_comparison.md](mzn_tm_comparison.md) shows the language beside MiniZinc, and [library.md](library.md) how a model is translated and checked.

## A first example

> Three people (Vera, Wyn, Zed) staff a ticket kiosk on Monday and Tuesday, mornings and afternoons.
> 1. Every shift needs someone.
> 2. Wyn can't work on Tuesday.
> 3. Nobody works more than 2 shifts.
>
> Goal: as few shifts as possible for Vera.

```
TABLE rota
    KNOWN   Person             IN (Vera, Wyn, Zed)
    KNOWN   (Shift, Day, Part) IN ((MonAM, 1, am), (MonPM, 1, pm), (TueAM, 2, am), (TuePM, 2, pm))
    UNKNOWN Works              IN 0..1

ANSWER rota

CONSTRAINT every_shift_staffed
    FOREACH s IN DOMAIN(rota.Shift)
    MUSTBE COUNT(rota[Shift = s, Works = 1]) >= 1

CONSTRAINT wyn_off_tuesday
    FOREACH wyn IN rota[Person = Wyn, Day = 2]
    MUSTBE wyn.Works = 0

CONSTRAINT max_two_shifts
    FOREACH p IN DOMAIN(rota.Person)
    MUSTBE COUNT(rota[Person = p, Works = 1]) <= 2

OBJECTIVE fewest_shifts_for_vera
    MINIMIZE COUNT(rota[Person = Vera, Works = 1])
```

The table has one row for each person and shift: 12 rows. A row is a **possibility** ("Vera works MonAM"), and the solver decides whether it happens: `Works` is 1 if it does, 0 if not. The rows are not the assignments; the assignments are the rows whose `Works` the solver sets to 1.

## From the request to the model

Writing the tables right is the hard part: the statements follow from them. Go through these steps, in this order, before writing.

**1. What does the plan say?** Complete the sentence "a plan says, for each ..., ...". That is the `ANSWER` table: its rows are the "for each", its `UNKNOWN` column is what is decided.

| a plan says | the table |
|---|---|
| for each thing, the one place, day or amount it gets | a row per thing, with what is known about it: `KNOWN (Parcel, Kg) IN ((Desk, 30), (Chair, 8))`, `UNKNOWN Truck IN (Small, Big)`, or `UNKNOWN Day IN 1..7`, or `UNKNOWN Amount IN 0..60` |
| for each pair, whether it happens (a person works several shifts, a guest may get no room) | a row per pair: `KNOWN (Person, Pay) IN ((Vera, 12), (Wyn, 15))`, `KNOWN Shift IN (MonAM, MonPM)`, `UNKNOWN Works IN 0..1` |
| for each position, what comes there (a route, a queue) | a row per position: `KNOWN Stop IN 1..3`, `UNKNOWN Shop IN (...)` |
| for each named number to find ("a < b < c"), its value | a row per name, with what the request says about it, its place in the order and its group: `KNOWN (Name, Place) IN ((A, 1), (B, 2), (C, 3))`, `UNKNOWN Value IN (2, 5, 9)`; not a row per value that chooses a name |
| for each period, how much is made and how much is left | a row per period: `KNOWN (Month, Need) IN ((1, 30), (2, 50), (3, 20))`, `UNKNOWN Made IN 0..60`, `UNKNOWN Left IN 0..40` |
| a few numbers of different kinds, each with limits of its own | one row, with no `KNOWN` column: `TABLE plan`, `UNKNOWN Tables IN 0..40`, `UNKNOWN Heat IN -10..30`; use them as `plan.Tables`, `plan.Heat` |

Decide each thing **once**. If each task has a chosen `Day`, there is no second table where each day has a chosen task. A row always gets a value: when a thing may get none, use a row per pair.

**2. What is known?** Each number or fact about a thing goes **in the same tuple as its name**, even when the request gives the names and the numbers in separate lists:
```
TABLE jobs
    KNOWN   (Task, Hours, Pay) IN ((Paint, 3, 40), (Sand, 2, 25), (Varnish, 1, 30))
    UNKNOWN Day                IN 1..2
```
**Lists are never matched by position.** The first value of one `KNOWN` line has nothing to do with the first value of another: every value of one is combined with every value of the other, as for people and shifts. Values go together only when they are in the same tuple, `(Paint, 3, 40)`. Nothing has a position to look up either: a row is found by its values, `jobs[Task = Paint]`, and if order matters, it needs a numbered column.

A fact about a pair (a cost for each person and job, a distance) goes in a table of its own, with a row for each pair, and is looked up: `costs[Person = p.Person, Job = p.Job].Cost`.

**3. Everything else is calculated.** Whether a truck is used, how many people are missing, the total cost: these follow from what is decided. Write them as expressions, where they are needed, even when the request calls them variables ("a binary variable says whether the truck is used"). **An `UNKNOWN` column is free**: the solver gives it whatever value makes the goal best, unless a `MUSTBE` ties it to the rest. So a column `Used IN 0..1` that no statement ties to the parcels is 0 in every row, and the trucks cost nothing.
```
OBJECTIVE lowest_fee_of_used_trucks
    MINIMIZE SUM(t.Fee * (COUNT(parcels[Truck = t.Truck]) > 0) FOR t IN trucks)
```
If you do declare such a column, tie it with an `=`, for every row, in the `CONSTRAINT` it belongs to:
```
CONSTRAINT used_if_it_carries
    FOREACH t IN trucks
    MUSTBE t.Used = (COUNT(parcels[Truck = t.Truck]) > 0)
```

**4. What must hold?** Each requirement becomes a `MUSTBE`. Leave a requirement out only when **no choice of values could break it** (each parcel has one row and one `Truck`, so it goes in one truck). "Handled in the objective" is no reason for a limit, and neither is "it follows from the order": if you can think of values that break it, write the `MUSTBE`. But don't state what the rows already say: `MUSTBE COUNT(parcels[Parcel = p]) = 1` has nothing to choose, and is an error. A sentence that only gives data, or says what counts in the goal, needs no `MUSTBE` either. Write also what the request takes for granted, in the block it belongs to: every job gets somebody; two talks in one room don't overlap; what is left this month is what was left last month, plus what is made, minus what is used.

**5. Check it as the solver would.** The solver looks for the cheapest plan that breaks no statement, however absurd. What is it? If nothing done at all, or everything at the same time, or a cost of 0 passes, a requirement or a tie of step 3 is missing. If two requirements can't both hold (the demand must be met, and a missing person costs 100), the softer one is a cost, not a `MUSTBE`.

## Blocks

A model is a sequence of blocks, each starting with its keyword and ending at the next one. Line breaks and indentation don't matter. Keywords are in capitals; comments start with `#`.

| block | meaning |
|---|---|
| `TABLE name` | a table, followed by its columns; a model may have several, and a table may hold data only (no `UNKNOWN`), such as distances |
| `    KNOWN Col IN (v1, v2, ...)` | a known column; the rows are every combination of the known columns; one value is a list too: `IN (100)` |
| `    KNOWN Col IN 1..5` | a known column of numbers |
| `    KNOWN (C1, C2, ...) IN ((a, 1, x), (b, 2, y), ...)` | known columns whose values go together: one tuple each |
| `    KNOWN (C1, C2) IN ((a, (x, y)), (b, (y)), ...)` | a cell may hold a list, `(x, y)`: use the column only after `IN`, `s.Name IN r.C2` or `t[Name IN r.C2]` |
| `    KNOWN (C1, C2) IN MAP(1..3, (5, 7, 4))` | the tuples `(1, 5), (2, 7), (3, 4)`, for a plain list of numbers in the request: the keys, a range or a list, `MAP((x, y, z), ...)`, then one value, or list of values, for each, in the same order |
| `    KNOWN (C1, C2, C3) IN MAP(1..2, 1..3, ((5, 7, 4), (6, 0, _)))` | the tuples of a matrix, such as a table of costs, `(1, 1, 5), (1, 2, 7), ...`: the keys of its lines, those of its columns, then the lines; `_` where a pair has none |
| `    KNOWN (C1, C2) IN FILE("data.csv")` | the tuples, from a CSV file, or in a `MAP` its values, `MAP(1..3, FILE("data.csv"))`: only when the request names the file; data given in the request is written in the model |
| `    KNOWN Col IN name` | a known column with the values of a `GLOBAL` |
| `    KNOWN (C1, C2) IN name` | known columns whose values go together, from a `GLOBAL` of tuples or a `MAP` |
| `    KNOWN A IN DOMAIN(t.Col)` and, on a line of its own, `KNOWN B IN DOMAIN(u.Col2)` | a row for every pair of a thing of the table `t` and a thing of the table `u` |
| `    KNOWN (C1, C2) IN ROWS (a, b) OF t, ROWS (b, a) OF t[...]` | known columns whose tuples come from the rows of a table of data: one expression of its columns per declared column (`b`, `Km * 1000`), by position; the brackets pick rows; duplicate rows count once; `ROWS` takes the rows of one table, never the pairs of two (the line above) |
| `    UNKNOWN Col IN 0..1` | an integer column the solver determines for every row |
| `    UNKNOWN Col IN 0..MAX(t.Col2)` | any range `a..b` may take its ends from `GLOBAL` numbers (`1..days`, `1..days - 1`) or from known columns of another table, with `MAX`, `MIN`, `SUM`, `COUNT`; in a condition and in brackets, also from a row (`cells[X IN c.X - 1..c.X + 1]`) |
| `    UNKNOWN Col IN (Van1, Van2, Van3)` | a name the solver determines; compare it with `=`, `<>` or `IN` |
| `    UNKNOWN Col IN DOMAIN(t.Col2)` | one of the values of a known column of another table (also for `KNOWN`; also `DOMAIN(t[...].Col2)`) |
| `GLOBAL name = (v1, v2, ...)` | a named group the request talks about (`seniors`), for `IN name`; optional. Also `GLOBAL name = DOMAIN(t[...].Col)`, the values of a known column in the rows a lookup picks (not for a `TABLE`'s own columns) |
| `GLOBAL name = ((a, 1), (b, 2), ...)` | the data of a table, kept apart from it: tuples, `MAP(...)`, or `FILE("data.csv")`; only for `KNOWN (C1, C2) IN name`, or the values of a `MAP`. Anywhere else, look the data up in the table |
| `GLOBAL name = e` | names a value or an expression for every block: a number (`GLOBAL cap = 35`), or what the solver decides (`GLOBAL hired = COUNT(...)`); each use reads as `e` |
| `ANSWER t` | the table that holds the plan (`ANSWER t1, t2` for several); its rows are what the solver reports |
| `CONSTRAINT name` | a requirement, followed by its statements: `CONSTRAINT max_two_shifts` |
| `OBJECTIVE name` | only if the request has a goal: statements ending with `MINIMIZE e` or `MAXIMIZE e` |
| `SOLVE goal1 THEN goal2 WITHOUT c1, c2` | which `OBJECTIVE` to solve for, or several, the most important first, and the `CONSTRAINT`s to leave out; [optional](#choosing-what-to-solve) with one goal or none |

Write the blocks in this order: the `GLOBAL`s that list values, the `TABLE`s, the `ANSWER`, the other `GLOBAL`s, the `CONSTRAINT`s, the `OBJECTIVE`, the `SOLVE`.

Every requirement needs a `CONSTRAINT` block, and the goal an `OBJECTIVE`, each with a name. When constraints can't hold together, their names tell you which ones; the goal's is shown with the value of the best plan.

A name is one word, in any case, that is no keyword: `max_two_shifts`, `MaxTwoShifts`. Each `CONSTRAINT` has its own, and holds all the statements of its requirement. It needs at least one statement: a requirement that the tables make impossible to break has no block. The request's own words, if you want them there, go in a comment.
```
CONSTRAINT max_two_shifts       # nobody works more than 2 shifts
    FOREACH p IN DOMAIN(rota.Person)
    MUSTBE COUNT(rota[Person = p, Works = 1]) <= 2
```

`ANSWER` names the tables that hold the plan: the playground shows them first and folds the others away. Without it, every table is shown.

### Choosing what to solve

A model is solved for its `OBJECTIVE`, with every `CONSTRAINT`. To compare goals, or see what a requirement costs, write them all and say at the end what to solve:
```
SOLVE lowest_cost WITHOUT max_two_shifts, wyn_off_tuesday
```

| | |
|---|---|
| no `SOLVE`, or `SOLVE` alone | the only `OBJECTIVE`, if there is one, and every `CONSTRAINT` |
| `SOLVE goal` | that `OBJECTIVE`; needed when the model has several |
| `SOLVE goal1 THEN goal2` | the best plans for `goal1` and, among those, the best for `goal2`; and so on, with more `THEN`s |
| `SOLVE WITHOUT c1, c2` | the only `OBJECTIVE`, if there is one, and every `CONSTRAINT` but these |
| `SOLVE goal WITHOUT c1, c2`, `SOLVE goal1 THEN goal2 WITHOUT c1, c2` | both |

With `THEN`, the first goal is never given up for the second: `SOLVE lowest_cost THEN even_spread` spends nothing more to spread the work better. To trade one for the other, say how much each is worth in one `OBJECTIVE`: `MINIMIZE 10 * SUM(...) + MAX(...)`. The result gives the value of each goal. A plan is an answer only if it is proven best for all of them within the time limit, which they share.

There is at most one `SOLVE`. It names what is left out, not what is used, so a requirement added later holds without being listed. What is left out is still checked for mistakes, and the result says what it was: `left out: max_two_shifts, wyn_off_tuesday`.

## More about tables

Many of the examples below use one more request:

> Three parcels, the Desk (30 kg), the Chair (8 kg) and the Shelf (20 kg), go on two trucks, the Small one (25 kg) and the Big one (60 kg).
> 1. A truck carries no more than its size.
> 2. The Desk goes on the Big truck.
> 3. The Chair and the Shelf travel together.
>
> Goal: hire as few trucks as possible.

One row per parcel, with a chosen name:

```
TABLE parcels
    KNOWN   (Parcel, Kg) IN ((Desk, 30), (Chair, 8), (Shelf, 20))
    UNKNOWN Truck        IN (Small, Big)
```

Or a table of pairs, one row per parcel and truck, with a 0/1 choice:

```
TABLE loads
    KNOWN   (Parcel, Kg) IN ((Desk, 30), (Chair, 8), (Shelf, 20))
    KNOWN   Truck        IN (Small, Big)
    UNKNOWN On           IN 0..1
```

Then "every parcel on exactly one truck" is a requirement of its own (`FOREACH p IN DOMAIN(loads.Parcel)`, `MUSTBE COUNT(loads[Parcel = p, On = 1]) = 1`), where with a chosen name it holds by the table's design. A table of pairs is also the way to leave something out ("at most one truck", "as many parcels as possible"): with `COUNT(loads[Parcel = p, On = 1]) <= 1`, a parcel may have no truck. List only the pairs that are allowed, and no constraint is needed for the others.

A chosen name can have a value of its own for "nowhere", `UNKNOWN Truck IN (None, Small, Big)`, but to the solver `None` is a value like the others: `ALLDIFFERENT` lets one row only have it, and a lookup through the column (`trucks[Truck = p.Truck].Size`) finds no row for it, unless `trucks` has one (see [lookups with no row](#a-things-own-row)).

- **Several tables**: one per kind of thing. A table may hold data only, with no `UNKNOWN`, as long as another has one.
- **Chosen values.** A number may come from a range or a list, `UNKNOWN Col IN (1, 3, 5)`. A name is compared with `=`, `<>` and `IN`, never ordered or added.
- **`MAP(...)`** gives each key its value, for a list or a matrix whose values have no number or name beside them, and means the same as writing the tuples. With two parts, there is one tuple per key; a value in parentheses is a list in its cell with two columns, `KNOWN (Person, Likes) IN MAP(1..3, ((2, 3), (1), (2)))`, and several columns' values with more, `KNOWN (Worker, Fee, Most) IN MAP(1..3, ((40, 2), (65, 3), (30, 2)))`. With three parts it is a matrix. Each key is written once, there must be as many values, or lines, as keys, and one with `_` has no row. The keys may be a range, a list, a `GLOBAL` or a `DOMAIN(t.Col)`; the values a list, a `GLOBAL` or a `FILE`; and `GLOBAL Costs = MAP(...)` names the whole. A second list for the same rows is one more line, `KNOWN (Worker, Days) IN MAP(1..3, (5, 4, 5))`. Tuples that are complete need no `MAP`: `MAP((1, 40), (2, 65))` reads as the keys 1 and 40 with the values 2 and 65.
- **Lists in cells.** With one item per column already, an inner tuple is a **list** in its cell (`()` is an empty one, a single value a list of one). A list is used after `IN` or `NOT IN` only: `sites[Site IN a.Sites, Open = 1]`, `p.Car IN p.Likes`, `t[...].Sites`; `DOMAIN(areas.Sites)` is all the values in the lists. Not supported: a loop over a cell (loop over the rows it picks, `FOREACH s IN sites[Site IN a.Sites]`), and the list of a row found through a chosen value.
- **Nested tuples** are flattened to match the declared columns: `KNOWN (C1, C2, C3) IN (((a, b), 1))`.
- **Two lists of tuples with one column in common** are joined on it, whatever their order: `KNOWN (Key, A) IN ((a, 1), (b, 2))` and `KNOWN (Key, B) IN ((b, 3), (a, 4))`. Each key must occur exactly once in each list, and both must have the same keys.
- **A `GLOBAL` taken from a table**, `DOMAIN(t[...].Col)`, is computed once the tables are built, so a table's columns can't use it. No loop or `LOCAL` may take a `GLOBAL`'s name.

### Limits that come from the data

```
GLOBAL days = 6

TABLE transport
    ...
    UNKNOWN Day    IN 1..days
    UNKNOWN Amount IN 0..MAX(zones.Demand)
```

An end of a range is a number, a `GLOBAL` number, or one number of another table's `KNOWN` columns: `MAX`, `MIN`, `SUM` or `COUNT`, or the column of one row, `limits[Name = Oven].Size`; `MAX`, `MIN` or `SUM` of a `GLOBAL` list of numbers; also with `+ - * // % ^` between them. It works wherever a range does: `KNOWN Stop IN 1..COUNT(shops)`, `FOREACH d IN 1..days - 1`. They are computed before the search, so they can't use an `UNKNOWN` column.

In a condition and in brackets, an end may also be a value of a row or a loop: `r.Day IN r.From..r.To`, and the cells around `c`, `cells[X IN c.X - 1..c.X + 1, Y IN c.Y - 1..c.Y + 1]`. There a range is short for two comparisons.

The range of a loop may use the loops and rows before it: `FOREACH i IN 1..n, j IN i + 1..n` for every pair once, `FOREACH r IN routes, stop IN 1..r.Stops`, or, for three days in a row, `FOREACH d IN 1..days - 2` with `SUM(t[Day = e].Works FOR e IN d..d + 2)`. It is computed before the search, so it can't use what the solver chooses. When the first end is above the last, there is nothing to repeat.

Limits that differ from row to row don't go in an `UNKNOWN` column's range: they are usually a requirement ("lands between its earliest and latest time"), and as a `CONSTRAINT` they can be part of the explanation when there is no plan.

### Data apart from the tables

```
GLOBAL Drawers = (Top, Middle, Bottom)
GLOBAL Batches = ((Soup, 6), (Stew, 5), (Fish, 4))
GLOBAL Costs   = FILE("costs.csv")

TABLE batches
    KNOWN   (Batch, Litres) IN Batches
    UNKNOWN Drawer          IN Drawers

TABLE costs
    KNOWN (Batch, Drawer, Cost) IN MAP((Soup, Stew, Fish), Drawers, Costs)
```

Tuples, a `MAP`, a matrix's lines and a `FILE` may have a name, and mean the same as written in the table, so the data can change without touching the rest. The `GLOBAL` may come before or after the table. The columns get their names in the table, so the data has none of its own: `Batches[...]` or `FOREACH b IN Batches` is an error, and it is the table that is looked up. Each value stays in the tuple of its thing; when the names are in one list and their numbers in another, a `MAP` puts them together, in order: `KNOWN (Batch, Litres) IN MAP(Names, Amounts)`.

### Values from a file

```
TABLE facilities
    KNOWN (ID, FixedCost, Capacity) IN FILE("facilities.csv")

TABLE transport
    KNOWN (Facility, Zone, Cost) IN MAP(1..10, 1..20, FILE("costs.csv"))
```

The file is a CSV or, with the extension `.tsv`, has tabs between its values. A CSV may have semicolons instead of commas, as spreadsheets write it in some countries. Its path is relative to the model's directory. For now files work on the command line only, not in the playground.

- **Tuples**: the first line has the columns' names, and each line after it is a tuple. The columns are found by name, in any order, and others in the file are left out. Two lines with the same values are an error.
- **The values of a `MAP` with two parts**: just the values, all in one line or one per line.
- **A matrix, in a `MAP` with three**: one line per value of the first part and one value per value of the second, and nothing else; or the same with a first line and a first column of labels, which must be the keys in the `MAP`, in the same order. An empty cell is a pair with no row, as `_`.
- Values are as in a model: whole numbers, and names of one word (letters, digits and `_`). Anything else is an error with the file's line.

## Lookups

A **lookup** picks rows by their values, naming each column: `rota[Person = Zed, Shift = MonAM]`. All the tests in the brackets hold; a test is `Col = e`, `Col <> e`, `Col < e` (and `<= > >=`), `Col IN (v1, v2)`, `Col NOT IN (...)`, `Col IN 1..3` or `Col IN DOMAIN(u[...].Col2)` (the values another table lists) or `Col IN r.Col2` (the list in a cell of the row `r`), where `e` may be a value (`Zed`, `2`), a loop variable, or a column of a row in scope (`x.Day + 1`). `rota` alone is all its rows.

The same lookup is one row or several. Used as one value (`parcels[Parcel = Desk].Truck`, `LOCAL desk = parcels[Parcel = Desk]`) it must match exactly one row, which is checked when the model runs; inside `SUM`, `COUNT`, `MAX`, `MIN` and as the source of a `FOREACH`, any number.

| form | value |
|---|---|
| `t[...].Col` | the row's value of `Col`, when the lookup is used as one value: it must match exactly one row |
| `t.Col` | the column, all rows |
| `DOMAIN(t.Col)` | the values the column can take: the different values of a known column, the declared values of an unknown one |
| `DOMAIN(t[...].Col)` | the values of a known column in the rows the lookup picks (its tests on known columns, with fixed values; in a lookup's brackets, also with a loop variable or a known column of a row: `COUNT(sites[Site IN DOMAIN(covers[Area = a.Area].Site), Open = 1]) >= a.Need`) |

### Any condition in the brackets

Brackets take any condition on the row, not only `Col = value`:

```
seats[Line = 1 OR Kind = Aisle]                              # either
seats[NOT (Line = 1 AND Kind = Aisle)]
seats[ABS(Line - s.Line) + ABS(Place - s.Place) = 1]         # the neighbours of s
legs[From <> To]                                             # two columns of the same row
COUNT(p.Goes = 1 FOR p IN people[towns[Town = p.Town].Far = 1])
```

A bare name is a column of the table in the brackets; `s.Line` is another row's. The row that `FOR` or `FOREACH` names can be written too, `p IN people[p.Age > 17]`, and must be in a lookup or `COUNT` inside the brackets, whose bare names are its own table's. If a name in such a condition is also a loop's, a `LOCAL`'s, a `GLOBAL`'s or a value's, it is an error: rename one. (In `Col = e` the name before the operator is always the column, and a loop's name after it is the loop's: `seats[Line = Line]` works in `FOREACH Line IN 1..3`.) What brackets may test stays the same: known columns, except in aggregates. Looking up another row with the row's own values, as `people` does here, works in `SUM` and `COUNT`; in a `FOREACH`, put it after `WHENEVER`. There is no `WHERE`.

### A list that differs from row to row

A `DOMAIN` can also follow `IN` or `NOT IN` in a lookup's brackets, for a list that differs from row to row. "Area 1 can be covered from sites 1, 2 and 5" is a list in a cell (above), or three rows of a table of pairs, `KNOWN (Area, Site) IN ((1, 1), (1, 2), (1, 5), ...)`, and the lookup collects them: `FOREACH a IN areas`, then `MUSTBE COUNT(sites[Site IN DOMAIN(covers[Area = a.Area].Site), Open = 1]) >= a.Need`. Its own brackets take known values only: a value, a loop variable, a known column of a row.

### A thing's own row

When a truck has data or a decision of its own, it gets a table, and a parcel looks its truck's row up through its chosen `Truck`. "A parcel only goes on a hired truck":

```
TABLE trucks
    KNOWN   (Truck, Size) IN ((Small, 25), (Big, 60))
    UNKNOWN Hired         IN 0..1

CONSTRAINT only_hired_trucks
    FOREACH p IN parcels
    MUSTBE trucks[Truck = p.Truck].Hired = 1
```
```
FOREACH truck IN trucks, p IN parcels
MUSTBE truck.Hired = 1 WHENEVER p.Truck = truck.Truck
```
```
FOREACH truck IN trucks
MUSTBE truck.Hired = 1 OR COUNT(parcels[Truck = truck.Truck]) = 0
```

`trucks[Truck = p.Truck]` finds the row the parcel's chosen truck points to: the row's numbers (`Size`) and choices (`Hired`) follow the solver's choice. Its names other than the key can't be used, since they aren't known before the solver chooses. The keys must be different within the rows the rest of the lookup picks. Several keys find a row by a combination: `legs[From = a.Shop, To = b.Shop].Km`, the distance between two chosen stops.

**Lookups with no row.** If the chosen value has no row (`p.Truck` can be `None`, and `trucks` has no `None`), a test on the row fails, and only that test: `MUSTBE trucks[Truck = p.Truck].Size >= p.Kg WHENEVER p.Truck <> None` leaves a parcel with no truck alone, while the same `MUSTBE` without its `WHENEVER` rules `None` out. `NOT` of such a test holds. In a sum, a `MAX` or `MIN`, or an objective, a missing row has no number, and a value with no row is an error: give the table a row for it (`(None, 0)`), or sum over the others, `SUM(trucks[Truck = p.Truck].Cost FOR p IN parcels[Truck <> None])`. With several keys, a combination with no row (`legs` from a shop to itself) is ruled out there instead. The same goes for a row found by its own chosen value, `stops[Shop = Butcher]` when nobody has to go to the butcher's.

When known values settle a requirement, its rows aren't looked up at all. After the last place there is no other, and this asks nothing of it:

```
FOREACH p IN 1..5
MUSTBE jobs[Pos = p + 1].Start >= jobs[Pos = p].Start + 2 WHENEVER p < 5
```

`MUSTBE p = 5 OR ...` says the same, and the row may have a name, `LOCAL next = jobs[Pos = p + 1]`. Without such a condition a row that can never be there is an error, "found no row for 6".

**Each, or all together.** "A parcel fits in its truck" is about each parcel, `FOREACH p IN parcels MUSTBE p.Kg <= trucks[Truck = p.Truck].Size`; "a truck carries no more than its size" is about all its parcels together:

```
FOREACH truck IN trucks
MUSTBE SUM(parcels[Truck = truck.Truck].Kg) <= truck.Size
```

The two differ: the Chair (8) and the Shelf (20) each fit in the Small truck (25), but not together. Multiplying by the choice, `<= truck.Size * truck.Hired`, says both "no more than its size" and "nothing unless hired".

Then "hire as few trucks as possible" is `MINIMIZE SUM(trucks.Hired)`.

## Statements

| statement | meaning |
|---|---|
| `FOREACH r IN t[...]` | every statement after it, to the end of the block, for each row of the lookup, as `r` |
| `FOREACH v IN DOMAIN(t.Col)` | the same, for each value; also `IN (v1, v2, ...)`, `IN 1..5` or `IN name` (a `GLOBAL`) |
| `FOREACH a IN ..., b IN ...` | the same, for each combination; a later loop may use the names before it (`b IN t[Day = a.Day]`, `j IN i + 1..5`) |
| `LOCAL r = t[...]` | names the one row of a lookup, as `r`, for the statements after it; used only inside aggregates (`SUM(r.Col)`, `COUNT(r)`, `FOR x IN r`), it names all the rows the lookup picks |
| `LOCAL name = e` | names the value of `e` (a `SUM`, `d.Day + 1`) for the statements after it; `LOCAL z = t[...].Col` used only inside aggregates (`SUM(z)`) names the column |
| `MUSTBE cond` | a requirement on chosen values |
| `MUSTBE cond WHENEVER cond2` | the requirement `cond`, only when `cond2` holds: a condition on chosen values; one `WHENEVER`, at the end |
| `MINIMIZE e`, `MAXIMIZE e` | the goal; last statement of the `OBJECTIVE` |

A row is used as `r.Col`. In conditions: `= <> < <= > >=`, `AND`, `OR`, `NOT`, `x IN (v1, v2)`, `x NOT IN (...)`, `x IN 1..3`, and `+ - *`, `ABS(e)`, the absolute value, [`n % m`](#remainders-odd-even-every-third-round-a-circle), the remainder of a division, [`n // m`](#whole-divisions-and-powers), the division rounded down, and `a ^ n`, a power, on numbers. Use parentheses to group. A condition in parentheses is also a number, 1 if it holds and 0 if not: `(load > 0)`. A number that depends on a condition is [`(IF c THEN a ELSE b)`](#a-number-that-depends-on-a-condition). `IF` is never a statement: a requirement that holds only sometimes is `MUSTBE ... WHENEVER ...`.

How many rows have a value is a number to compare: `COUNT(t[..., Col = v]) = n`, `>= n` for at least, `<= n` for at most. None of them has it: `COUNT(t[..., Col = v]) = 0`. All of them have it: none has another, `COUNT(t[..., Col <> v]) = 0`. A chosen column always goes in the brackets with its value, `COUNT(rota[Shift = s, Works = 1])`: without it, `COUNT(rota[Shift = s])` is how many rows there are, chosen or not. `COUNT(...) <= 1` over two rows allows neither or either one, and forbids only both.

`ALLDIFFERENT(t[...].Col)` is a condition: the rows of the lookup all have different values of `Col`, a chosen column. Its brackets test known columns only. For two rows, `a.Col <> b.Col` is enough. It goes with `AND`, `OR`, `NOT` and `WHENEVER` like the other conditions, and may take a `LOCAL` that names the column.

### Loops

A `FOREACH` applies to **every statement after it, to the end of the block**, like "for each" in a sentence. A block has at most one: to loop over several things, put them all in it, with a comma between them, and each may use the names before it. A requirement that needs another `FOREACH` is two: write two `CONSTRAINT`s. Each loop variable and `LOCAL` needs a new name, not a table's.

```
FOREACH t IN trucks, p IN parcels[Kg > t.Size]
MUSTBE p.Truck <> t.Truck
```

A long list of loops can go on over the next lines, after a comma. "Two people in every shift, and at most three shifts each" has two loops with nothing in common, so it is two requirements, and a conflict can say which of them can't hold:

```
CONSTRAINT two_people_a_shift
    FOREACH s IN DOMAIN(rota.Shift)
    MUSTBE COUNT(rota[Shift = s, Works = 1]) >= 2

CONSTRAINT max_three_shifts_each
    FOREACH p IN DOMAIN(rota.Person)
    MUSTBE COUNT(rota[Person = p, Works = 1]) <= 3
```

The `FOR` of an aggregate takes its loops in the same way: `SUM(e FOR x IN a, y IN b[...])`.

### Conditions on chosen values

"A parcel on the Small truck weighs at most 25 kg" is the requirement, then its condition:

```
FOREACH p IN parcels
MUSTBE p.Kg <= 25 WHENEVER p.Truck = Small
```

These say the same:

```
FOREACH p IN parcels
MUSTBE p.Truck <> Small OR p.Kg <= 25
```
```
FOREACH p IN parcels[Kg > 25]
MUSTBE p.Truck <> Small
```

`MUSTBE a WHENEVER b` holds when `b` fails or `a` holds: the condition comes last, as in the sentence, and guards the whole requirement before it (`MUSTBE a OR b WHENEVER c`). A `MUSTBE` has at most one `WHENEVER`. The lookup of a `FOREACH` picks rows by given columns only: a test on a chosen column there is an error that points to `WHENEVER`. In a lookup inside `SUM` and `COUNT`, a test on a chosen column decides which rows count. 

A bare name that is no row, loop variable, `LOCAL` or `GLOBAL` is a value, so it is compared with something that can have that value: `p.Truck = Small`, `t <> Red`, or a `GLOBAL` of one value that switches a requirement on or off (`WHENEVER mode = Fast`). Compared with a number (`WHENEVER totl <> 0`) or with another value, it is an error: usually a name misspelt, or a column without its row.

**A trap.** `MUSTBE load > 0 WHENEVER load <= 60` is accepted, and says nothing when every load is positive: the capacity is lost. Write the requirement itself (`MUSTBE load <= 60`), and use `WHENEVER` only for a real condition.

### Known and unknown

- `MUSTBE` must constrain an `UNKNOWN` column. It may also test `KNOWN` ones: `r.Day = 1 OR r.Works = 0`.
- A lookup used as one value (`t[...].Col`, `LOCAL r = t[...]`) picks one row. Its brackets test **KNOWN** columns (`rota[Person = Zed, Shift = MonAM]`); or a known column against an unknown value, to find the row that value points to (`trucks[Truck = p.Truck]`); or the row's own **UNKNOWN** column against known values (`stops[Shop = Baker].Stop`, the stop at which Baker is): then exactly one row must pass, as the solver decides. A row found through an unknown value has all its columns depending on the solver. Inside `SUM`, `COUNT`, `MAX` and `MIN`, a lookup may test unknown columns.
- The lookup of a `FOREACH` picks rows by **KNOWN** columns. For a requirement that holds only when an unknown value is something, write the requirement, then the condition after `WHENEVER`: `MUSTBE zed.Day <> 1 WHENEVER zed.Works = 1`.
- In a lookup, a bare word after the test is a value (`Person = Wyn`), unless it is a loop variable or a column of the table (`legs[From <> To]`).

## Aggregates

| aggregate | value |
|---|---|
| `SUM(t[...].Col)`, `MAX(t[...].Col)`, `MIN(t[...].Col)` | the sum, the largest, the smallest value of a column in the rows of a lookup |
| `SUM(t[...].A * t[...].B)`, `MAX`, `MIN` | of the columns of one lookup combined row by row, as `SUM(x.A * x.B FOR x IN t[...])`; columns of two different lookups need `FOR` |
| `COUNT(t[...])` | how many rows the lookup picks |
| `SUM(e FOR x IN t[...])`, `MAX(...)`, `MIN(...)` | of an expression of each row: `SUM(x.Hours * x.Does FOR x IN jobs)` |
| `COUNT(cond FOR x IN t[...])` | how many rows meet a condition |
| `SUM(e FOR v IN DOMAIN(t.Col))`, `MAX`, `MIN`, `COUNT(cond FOR v IN ...)` | over values: a `DOMAIN`, a list `(Van1, Van2)`, `1..5` or a `GLOBAL` |
| `SUM(e FOR x IN a[...], y IN b[...])`, `COUNT(cond FOR x IN ..., y IN ...)` | over pairs of rows of two tables (or twice the same); `b`'s lookup may use `x` |
| `MAX(e1, e2, ...)`, `MIN(e1, e2, ...)` | of a few values |

A lookup inside an aggregate may test unknown columns: the row then counts only when the test holds, as the solver decides (`SUM(boxes[Van = Van1].Kg)`, the load of Van1). An aggregate's expression may look rows up with its own row or value: `SUM(legs[From = stops[Stop = i].Shop, To = stops[Stop = i + 1].Shop].Km FOR i IN 1..4)` adds up the legs between consecutive stops.

An aggregate can also range over pairs of rows from two tables (or twice from the same table): `SUM(x.Kg * t.Size FOR x IN parcels, t IN trucks[Truck = x.Truck])` has one term per parcel and its truck, and `COUNT(cond FOR x IN parcels, t IN trucks[...])` counts the pairs that meet a condition. The second lookup may use the first row. `MAX` and `MIN` over pairs test given columns only.

With a table of pairs, the totals are over the 0/1 choice: `SUM(x.Kg * x.On FOR x IN loads[Truck = t])`, or, the same row by row, `SUM(loads[Truck = t].Kg * loads[Truck = t].On)`: columns of one lookup combine row by row inside an aggregate (of two different lookups, they need `FOR`). A `LOCAL` used only inside aggregates names the rows of its lookup: `LOCAL mine = loads[Truck = t]` then `SUM(mine.Kg * mine.On)`, `COUNT(mine)`; or a column, `LOCAL kg = parcels[Truck = t].Kg` then `SUM(kg)`. Used anywhere as one value, a `LOCAL` of a lookup names its one row.

A `COUNT` whose brackets test known columns only is a number of rows, fixed before the search. A requirement or a goal made only of such numbers (`COUNT(loads[Truck = Small]) <= 1`, with `On = 1` forgotten) is an error that names the column to test; next to something chosen they are fine.

## Numbers

### Distances

`ABS(e)` is the absolute value: `MINIMIZE SUM(ABS(x.Day - x.Due) FOR x IN tasks)`; `MAX(x.Day - x.Due, x.Due - x.Day)` is the same, solved more slowly. When early and late have different costs, use `MAX(0, ...)` for each side.

### Remainders: odd, even, every third, round a circle

`n % m` is what is left of `n` divided by `m`:

```
MUSTBE COUNT(seats[Table = t, Taken = 1]) % 2 = 0                     # an even number at each table
FOREACH d IN days[Day % 7 = 0]                                       # every seventh day
MUSTBE seats[Seat = s.Seat % 8 + 1].Team <> s.Team                   # the next of 8 seats round a table, from 1
MUSTBE seats[Seat = (s.Seat + 1) % 8].Team <> s.Team                 # the same, numbered from 0
```

`m` is known and positive: a number, a `GLOBAL`, a loop variable, a `KNOWN` column of a row, or one number of a table, `COUNT(seats)`. The result goes from 0 to `m - 1`, also for a negative `n`: `-1 % 8` is 7, so `(s.Seat - 1) % 8` is the seat before, numbered from 0. (Some languages, MiniZinc among them, give -1.) `%` is read like `*`, before `+` and `-`.

### Whole divisions and powers

`n // m` is how many times `m` goes into `n`, rounded down, and `a ^ n` is `a` multiplied by itself `n` times:

```
MUSTBE boxes.Full = SUM(orders.Items) // 12                          # full boxes of 12
MUSTBE (s.Seat - 1) // 4 + 1 = s.Row                                 # seats 1 to 4 are in row 1, 5 to 8 in row 2
MINIMIZE SUM(team[Side = left].Weight) ^ 2 + SUM(team[Side = right].Weight) ^ 2
```

What follows `//` or `^` is known and positive, as for `%`: a number, a `GLOBAL`, a loop variable, a `KNOWN` column of a row, or one number of a table. `//` rounds down also below 0, `-7 // 3` is -3, so that `n` is always `m * (n // m) + n % m`. (Prolog's `//` and MiniZinc's `div` give -2.) `//` is read like `*` and `%`; `^` comes before them, and before a minus: `-2 ^ 2` is -4. The ends of a range may use both: `1..days // 7`.

There is no `/`. In a comparison, `x / 2 <= 20` usually means half of `x`, fractions included: write `x <= 40`. `x // 2 <= 20` lets 41 pass, as 41 // 2 is 20.

### A number that depends on a condition

```
MINIMIZE SUM(x.Hours * (IF x.Group = X THEN 2 ELSE 3) FOR x IN sessions)

MUSTBE r.Stock = (IF r.Period = 1 THEN 0 ELSE stock[Period = r.Period - 1].Stock) + r.Made - r.Sold
```

`(IF c THEN a ELSE b)` is `a` when `c` holds and `b` otherwise.

- It is always in parentheses, its own or a function's (`SUM(IF ... FOR x IN t)`, `MAX(0, IF ...)`), so that it is clear where `b` ends. `ELSE` is required: `ELSE 0` adds nothing.
- Several cases: `(IF c1 THEN a ELSE IF c2 THEN b ELSE d)`.
- `a` and `b` are numbers. For names or requirements, write a `MUSTBE ... WHENEVER c` for each case.
- When `c` is known before the solver starts, as `r.Period = 1` is, only the branch it picks is read: there is no period 0 to look up. When the solver decides it, a lookup by a chosen value needs its row only if its branch is taken: `(IF p.Van <> None THEN vans[Van = p.Van].Cost ELSE 0)`.
- For the amount past a limit, `MAX(0, x - limit)` is simpler. `(c)` alone is still 1 or 0.

## Idioms

Check that every condition in a requirement (who, which shifts, how many) is in its `CONSTRAINT` block, and nothing from another requirement. Name each row after what it stands for (`wyn`, `late`, `parcel`), with a short name of its own inside an aggregate (`x`).

### Yes or no for each pair

**One row, some rows, "only".** Look up one row and constrain it; or pick the rows in a `FOREACH`, with every word of the requirement in the lookup. "Only" some means that the others are 0.
```
CONSTRAINT zed_monday_morning
    MUSTBE rota[Person = Zed, Shift = MonAM].Works = 1

CONSTRAINT wyn_off_tuesday
    FOREACH wyn IN rota[Person = Wyn, Day = 2]
    MUSTBE wyn.Works = 0

CONSTRAINT zed_only_mornings
    FOREACH zed IN rota[Person = Zed, Part <> am]
    MUSTBE zed.Works = 0
```

**How many, per group.** Loop over the groups' values with `DOMAIN`, and `COUNT` the rows of each group that are chosen. A kind of thing goes in the lookup.
```
CONSTRAINT two_each_afternoon
    FOREACH s IN DOMAIN(rota[Part = pm].Shift)
    MUSTBE COUNT(rota[Shift = s, Works = 1]) = 2

CONSTRAINT one_shift_a_day
    FOREACH p IN DOMAIN(rota.Person), d IN DOMAIN(rota.Day)
    MUSTBE COUNT(rota[Person = p, Day = d, Works = 1]) <= 1

CONSTRAINT vera_or_zed_each_shift
    FOREACH s IN DOMAIN(rota.Shift)
    MUSTBE COUNT(rota[Shift = s, Person IN (Vera, Zed), Works = 1]) >= 1

CONSTRAINT monday_morning_busier
    MUSTBE COUNT(rota[Shift = MonAM, Works = 1]) > COUNT(rota[Shift = MonPM, Works = 1])
```

**Two rows together.** Put both in one lookup and count them; or loop over one, look the other up, and relate them.
```
CONSTRAINT vera_and_wyn_apart
    FOREACH s IN DOMAIN(rota.Shift)
    MUSTBE COUNT(rota[Person IN (Vera, Wyn), Shift = s, Works = 1]) <= 1

CONSTRAINT vera_and_wyn_together
    FOREACH vera IN rota[Person = Vera]
    MUSTBE vera.Works = rota[Person = Wyn, Shift = vera.Shift].Works

CONSTRAINT not_monday_pm_then_tuesday_am
    FOREACH p IN DOMAIN(rota.Person)
    MUSTBE COUNT(rota[Person = p, Shift IN (MonPM, TueAM), Works = 1]) <= 1
```

**The next day, every day.** Give the table a numbered column, and look the next row up with `+ 1`. Leave out the rows that have no next one: a lookup used as one value needs exactly one row.
```
CONSTRAINT no_morning_after_afternoon
    FOREACH late IN rota[Part = pm, Day < 2]
    MUSTBE rota[Person = late.Person, Day = late.Day + 1, Part = am].Works = 0 WHENEVER late.Works = 1
```

**Values in increasing order.** Number the places in a `KNOWN` column, and let the solver choose the value of each: one statement compares every row with the next. The last one has no next row, so nothing is required of it. With two groups, each in order, add `Group = t.Group` to the brackets.
```
TABLE tickets
    KNOWN   (Ticket, Step) IN ((Child, 1), (Student, 2), (Adult, 3), (Premium, 4))
    UNKNOWN Price          IN 5..40

CONSTRAINT three_more_each_step
    FOREACH t IN tickets, next IN tickets[Step = t.Step + 1]
    MUSTBE next.Price >= t.Price + 3
```

**Only the allowed pairs, and maybe none.** One row per pair that is allowed; the others don't exist. "At most one" is `<= 1`; if each must get one, `= 1`.
```
# One row per guest and room they like.
TABLE stays
    KNOWN   (Guest, Room) IN ((Ann, 1), (Ann, 2), (Bob, 2), (Cy, 2))
    UNKNOWN Happens       IN 0..1

CONSTRAINT one_room_per_guest
    FOREACH g IN DOMAIN(stays.Guest)
    MUSTBE COUNT(stays[Guest = g, Happens = 1]) <= 1

CONSTRAINT one_guest_per_room
    FOREACH r IN DOMAIN(stays.Room)
    MUSTBE COUNT(stays[Room = r, Happens = 1]) <= 1

OBJECTIVE most_guests_with_a_room
    MAXIMIZE COUNT(stays[Happens = 1])
```

**A shortage that costs.** When the request puts a price on what is missing, falling short is allowed: count it in the goal, and don't require the full number.
```
TABLE needs
    KNOWN (Shift, Need) IN ((MonAM, 2), (MonPM, 1), (TueAM, 1), (TuePM, 2))

OBJECTIVE lowest_cost_of_missing_and_worked
    MINIMIZE SUM(50 * MAX(0, n.Need - COUNT(rota[Shift = n.Shift, Works = 1])) FOR n IN needs)
           + 8 * COUNT(rota[Works = 1])
```

**Balance.** Minimize the largest total: `MINIMIZE MAX(COUNT(rota[Person = p, Works = 1]) FOR p IN DOMAIN(rota.Person))`.

### One place for each thing

**Totals per place, and what a place costs.** A table for the things, with their choice, and a table for the places, with what is known about them. A total per place looks the place up; a thing's place is looked up through its choice.
```
TABLE parcels
    KNOWN   (Parcel, Kg) IN ((Desk, 30), (Chair, 8), (Shelf, 20))
    UNKNOWN Truck        IN (Small, Big)

TABLE trucks
    KNOWN (Truck, Size, Fee) IN ((Small, 25, 40), (Big, 60, 70))

CONSTRAINT truck_size
    FOREACH t IN trucks
    MUSTBE SUM(parcels[Truck = t.Truck].Kg) <= t.Size

CONSTRAINT desk_in_big_truck
    MUSTBE parcels[Parcel = Desk].Truck = Big

CONSTRAINT small_truck_max_25_kg
    FOREACH p IN parcels
    MUSTBE p.Kg <= 25 WHENEVER p.Truck = Small

OBJECTIVE lowest_fee_of_used_trucks
    MINIMIZE SUM(t.Fee * (COUNT(parcels[Truck = t.Truck]) > 0) FOR t IN trucks)
```
Or, when the goal is the number of trucks:
```
OBJECTIVE fewest_trucks
    MINIMIZE COUNT(COUNT(parcels[Truck = t.Truck]) > 0 FOR t IN trucks)
```

**A cost for each thing and place.** One row per pair, looked up with the choice.
```
TABLE costs
    KNOWN (Parcel, Truck, Cost) IN ((Desk, Small, 9), (Desk, Big, 6), (Chair, Small, 3),
                                    (Chair, Big, 4), (Shelf, Small, 5), (Shelf, Big, 5))

OBJECTIVE lowest_total_cost
    MINIMIZE SUM(costs[Parcel = p.Parcel, Truck = p.Truck].Cost FOR p IN parcels)
```

**Lists that go with things.** When the request repeats a sentence with other names and numbers ("Area 1 needs 2 of the sites A, B and C. Area 2 needs 1 of the sites B and D. ..."), those are data: a table with a list in a cell, and the requirement once, in a loop. A list goes after `IN`, never before it.
```
TABLE sites
    KNOWN   (Site, Cost) IN ((A, 4), (B, 2), (C, 3), (D, 5))
    UNKNOWN Open         IN 0..1

TABLE areas
    KNOWN (Area, Need, Sites) IN ((1, 2, (A, B, C)), (2, 1, (B, D)))

CONSTRAINT enough_sites_per_area
    FOREACH a IN areas
    MUSTBE COUNT(sites[Site IN a.Sites, Open = 1]) >= a.Need
```
The other way round, the rows whose list holds a value: write the value first, in a condition. `DOMAIN` of a column of lists is all the values in them.
```
TABLE courses
    KNOWN   (Course, Topics) IN ((Basics, (law, tax)), (Plus, (tax, audit)), (Full, (law, tax, audit)))
    UNKNOWN Taken            IN 0..1

CONSTRAINT every_topic_taken
    FOREACH t IN DOMAIN(courses.Topics)
    MUSTBE COUNT(t IN x.Topics AND x.Taken = 1 FOR x IN courses) >= 1
```

### Times and order

**Dates.** One row per task, with a chosen `Day`.
```
CONSTRAINT review_before_print_not_on_layout_day
    MUSTBE tasks[Task = Review].Day < tasks[Task = Print].Day AND tasks[Task = Print].Day <> tasks[Task = Layout].Day

CONSTRAINT max_two_tasks_a_day
    FOREACH d IN DOMAIN(tasks.Day)
    MUSTBE COUNT(tasks[Day = d]) <= 2

CONSTRAINT tasks_on_different_days
    MUSTBE ALLDIFFERENT(tasks.Day)
```

**One at a time, in an order to choose.** Of two things that share a room or a machine, one ends before the other starts: an `OR` with both orders. A condition for each order, `WHENEVER a.Start < b.Start`, isn't enough: both could start at the same time.
```
TABLE talks
    KNOWN   (Talk, Minutes) IN ((Opening, 40), (Demo, 20), (Panel, 30))
    UNKNOWN Start           IN 0..120

CONSTRAINT one_talk_at_a_time
    FOREACH a IN talks, b IN talks[Talk <> a.Talk]
    MUSTBE a.Start + a.Minutes <= b.Start OR b.Start + b.Minutes <= a.Start

OBJECTIVE earliest_end
    MINIMIZE MAX(x.Start + x.Minutes FOR x IN talks)
```

**A cost only past a limit** (early or late, over or under). `MAX(0, ...)` is the amount past it, and 0 on the other side; at one rate either way, `ABS(x.Day - x.Due)`.
```
TABLE tasks
    KNOWN   (Task, Due, EarlyCost, LateCost) IN ((Review, 3, 1, 5), (Print, 5, 2, 9))
    UNKNOWN Day IN 1..7

OBJECTIVE lowest_cost_early_or_late
    MINIMIZE SUM(x.EarlyCost * MAX(0, x.Due - x.Day) + x.LateCost * MAX(0, x.Day - x.Due) FOR x IN tasks)
```

**What is left from one period to the next.** One row per period; one statement ties each period to the one before, and the first to the start.
```
TABLE months
    KNOWN   (Month, Need, Price) IN ((1, 30, 5), (2, 50, 7), (3, 20, 9))
    UNKNOWN Made                 IN 0..60
    UNKNOWN Left                 IN 0..40

CONSTRAINT stock_from_month_to_month
    FOREACH m IN months
    MUSTBE m.Left = (IF m.Month = 1 THEN 10 ELSE months[Month = m.Month - 1].Left) + m.Made - m.Need

CONSTRAINT nothing_left_at_end
    MUSTBE months[Month = 3].Left = 0

OBJECTIVE lowest_cost_of_making_and_keeping
    MINIMIZE SUM(x.Price * x.Made + 2 * x.Left FOR x IN months)
```

**A route: stops in order.** One row per stop, in order, with the place chosen for it; data that goes with pairs of places (distances) in a table of its own, with no `UNKNOWN` column, and a second one with both directions, built from it with `ROWS`. The length is the sum of the legs between consecutive stops; "before" compares the stops at which two places are.

> A van leaves the Yard, visits three shops, Baker, Smith and Cook, and comes back to the Yard. Distances in km: Yard-Baker 5, Yard-Smith 1, Yard-Cook 3, Baker-Smith 2, Baker-Cook 4, Smith-Cook 3, the same both ways.
> 1. The van visits each shop once.
> 2. The van starts and ends at the Yard.
> 3. Baker comes before Cook.
>
> Goal: the shortest route.

```
# Three shops: three stops. The Yard is not a stop: it is fixed by the request.
TABLE stops
    KNOWN   Stop IN 1..3
    UNKNOWN Shop IN (Baker, Smith, Cook)

TABLE distances
    KNOWN (From, To, Km) IN ((Yard, Baker, 5), (Yard, Smith, 1), (Yard, Cook, 3),
                             (Baker, Smith, 2), (Baker, Cook, 4), (Smith, Cook, 3))

# The same both ways.
TABLE legs
    KNOWN (From, To, Km) IN ROWS (From, To, Km) OF distances, ROWS (To, From, Km) OF distances

ANSWER stops

CONSTRAINT each_shop_once
    MUSTBE ALLDIFFERENT(stops.Shop)

CONSTRAINT baker_before_cook
    MUSTBE stops[Shop = Baker].Stop < stops[Shop = Cook].Stop

OBJECTIVE shortest_route
    MINIMIZE legs[From = Yard, To = stops[Stop = 1].Shop].Km
           + SUM(legs[From = stops[Stop = i].Shop, To = stops[Stop = i + 1].Shop].Km FOR i IN 1..2)
           + legs[From = stops[Stop = 3].Shop, To = Yard].Km
```

## Several ways to say it

Each group of blocks says one thing in different ways, about the parcels and the trucks. None is better for the solver, unless the text says so: take the one that reads like the request.

### A total per group

"A truck carries at most 60 kg":

```
FOREACH t IN DOMAIN(parcels.Truck)
MUSTBE SUM(parcels[Truck = t].Kg) <= 60
```
```
FOREACH t IN (Small, Big)
MUSTBE SUM(parcels[Truck = t].Kg) <= 60
```
```
FOREACH p IN parcels
MUSTBE SUM(parcels[Truck = p.Truck].Kg) <= 60
```
```
MUSTBE MAX(SUM(parcels[Truck = t].Kg) FOR t IN DOMAIN(parcels.Truck)) <= 60
```

The third says it for the truck of each parcel, which comes to the same, since an empty truck carries nothing. `DOMAIN(parcels.Truck)` is the values the unknown column can take; for a known column, it is its different values, and `DOMAIN(t[...].Col)` those of the rows a lookup picks: `FOREACH d IN DOMAIN(roster[Meal = dinner].Day)` goes over the days that have a dinner.

### One value, one row

"The Desk goes on the Big truck":

```
MUSTBE parcels[Parcel = Desk].Truck = Big
```
```
LOCAL desk = parcels[Parcel = Desk]
MUSTBE desk.Truck = Big
```
```
FOREACH desk IN parcels[Parcel = Desk]
MUSTBE desk.Truck = Big
```
```
MUSTBE COUNT(parcels[Parcel = Desk, Truck = Big]) = 1
```

### Two rows

"The Chair and the Shelf travel together":

```
MUSTBE parcels[Parcel = Chair].Truck = parcels[Parcel = Shelf].Truck
```

With pairs: `FOREACH t IN DOMAIN(loads.Truck)`, then `MUSTBE loads[Parcel = Chair, Truck = t].On = loads[Parcel = Shelf, Truck = t].On`.

### Counting what meets a condition

"At most two parcels on the Small truck":

```
MUSTBE COUNT(parcels[Truck = Small]) <= 2
```
```
MUSTBE COUNT(p.Truck = Small FOR p IN parcels) <= 2
```
```
MUSTBE SUM((p.Truck = Small) FOR p IN parcels) <= 2
```

A condition in parentheses is a number, 1 if it holds and 0 if not, anywhere a number goes: `SUM(x.Kg * (x.Truck = Big) FOR x IN parcels)` is the Big truck's load.

### How many rows are chosen

With a 0/1 choice, "the Desk and the Shelf are not both on the Small truck":

```
MUSTBE COUNT(loads[Parcel IN (Desk, Shelf), Truck = Small, On = 1]) <= 1
```
```
MUSTBE SUM(loads[Parcel IN (Desk, Shelf), Truck = Small].On) <= 1
```

Both are solved the same way. "The Chair goes on no truck but the Big one" is `MUSTBE COUNT(loads[Parcel = Chair, Truck <> Big, On = 1]) = 0`. For "every row picked is chosen", say that none is not, `COUNT(loads[..., On = 0]) = 0`, or compare with the number of rows, `COUNT(loads[..., On = 1]) = COUNT(loads[...])`. The same works for any column: `COUNT(parcels[Kg > 25, Truck <> Big]) = 0`.

### All different

"Every parcel on a truck of its own":

```
MUSTBE ALLDIFFERENT(parcels.Truck)
```
```
FOREACH t IN DOMAIN(parcels.Truck)
MUSTBE COUNT(parcels[Truck = t]) <= 1
```
```
FOREACH p IN parcels, q IN parcels[Parcel <> p.Parcel]
MUSTBE p.Truck <> q.Truck
```

`ALLDIFFERENT` takes one chosen column of the rows that known tests pick (`ALLDIFFERENT(t[Day = d].Col)`, or a `LOCAL` that names the column). On its own in a `MUSTBE` it is also the strongest for the solver, which sees at once that three parcels can't have two trucks. A sum doesn't say it: `SUM(t.Order) = 6` for three rows in 1..3 also allows 2, 2, 2.

### How many groups meet a condition

"Hire as few trucks as possible", with the trucks with any load as the hired ones:

```
MINIMIZE COUNT(SUM(parcels[Truck = t].Kg) > 0 FOR t IN DOMAIN(parcels.Truck))
```
```
MINIMIZE SUM((SUM(parcels[Truck = t].Kg) > 0) FOR t IN (Small, Big))
```

Aggregates go over the rows of a lookup or over values: a `DOMAIN`, a list (`(Small, Big)`, `1..5`) or a `GLOBAL`.

## Common mistakes

| wrong | right |
|---|---|
| `GLOBAL hours = (3, 2, 1)` and then `hours[2]` | a table, `KNOWN (Task, Hours) IN (...)`, and `jobs[Task = Sand].Hours`: nothing is looked up by its position |
| `rota[p, s]` | `rota[Person = p, Shift = s]` |
| `FOR x IN jobs WHERE x.Task = Paint` | `FOR x IN jobs[Task = Paint]`: brackets pick the rows |
| `cells[(X, Y) <> (c.X, c.Y)]` | `cells[X <> c.X OR Y <> c.Y]`: one value at a time |
| `parcels.Kg <= 30`, for each parcel | `FOREACH p IN parcels`, `MUSTBE p.Kg <= 30` |
| `a => b`, `a -> b`, `IF a THEN MUSTBE b` | `MUSTBE b WHENEVER a` |
| `0.5 * x <= 20`, `x / 2 <= 20` | `x <= 40`; there are no decimals and no `/`. `x // 2 <= 20` is not the same: it is rounded down, so it lets 41 pass |
| `areas[Sites = A]`, `areas[Sites IN A]` | a list goes after `IN`: `COUNT(A IN x.Sites FOR x IN areas)` |
| `SUM(e FOR x in t)` | `SUM(e FOR x IN t)`: keywords are in capitals |
| an `UNKNOWN` for a total, or for what is used, and no `MUSTBE` that ties it | the expression itself, or a `MUSTBE ... =` for every row |

## Names and numbers

- Keep the request's own names for things (`MonAM`, `Review`), in one word: "Facility 1" is `Facility1`. When the request counts from 0, so do the names and numbers: six places numbered from 0 are `0..5`, not `1..6`.
- Split names into the parts the requirements talk about, as known columns that go together: `(MonAM, 1, am)` in rows `(Shift, Day, Part)`, so that "mornings" is `Part = am` and "the next day" is `Day = r.Day + 1`. Number what has an order.
- Numbers are whole. Multiply both sides of a comparison: "half of A minus a quarter of B is at most 20" is `2 * A - B <= 80`.
- The range of a column is what is possible, wide enough for every row (negative too, if the request allows it); the request's own limits are requirements: "we have four days" is a `CONSTRAINT`, so that a conflict can name it.
- A `GLOBAL` list is only for a group the request names that is no column of a table: `GLOBAL seniors = (Vera, Zed)`, then `Person IN seniors`. A number that several blocks use is a `GLOBAL` too.
- Numbers that go with each thing (a task's hours, a parcel's weight, a price) go in the same tuple as its name, and are used as `r.Col`:
  ```
  TABLE jobs
      KNOWN   (Task, Hours) IN ((Paint, 3), (Sand, 2), (Varnish, 1))
      KNOWN   Day           IN 1..2
      UNKNOWN Does          IN 0..1

  CONSTRAINT max_four_hours_a_day
      FOREACH d IN DOMAIN(jobs.Day)
      MUSTBE SUM(x.Hours * x.Does FOR x IN jobs[Day = d]) <= 4
  ```
  Separate columns, `KNOWN Task IN (Paint, Sand, Varnish)` and `KNOWN Hours IN (3, 2, 1)`, would be a **cross product**: a row for every task with every number of hours, 9 rows instead of 3, and Paint would also take 1 hour.

## Spelling

Keywords are upper case only. A keyword in another case is an error naming the keyword where the keyword belongs: `in`, `For`, `and`… anywhere; `Constraint`, `Foreach`, `Known`… first on a line; `count(`, `Sum(`, `abs(`… before a parenthesis. Elsewhere such a word is a name: a column `Count`, a guard `Max`, a `Table` to pack. `!=` is read as `<>`. Numbers are whole, with no decimals and no `/`: scale a comparison instead (`0.5 * x <= 20` is `5 * x <= 200`). Names are one word (`Facility1`, not `Facility 1`), and every test in brackets names its column (`t[Facility = x.Source]`, not `t[x.Source]`); each of these mistakes has its own error message. Line breaks and indentation don't matter. `COUNT(x IN ...)` and `SUM(x IN ...)` without `FOR` are errors that say what to write.
