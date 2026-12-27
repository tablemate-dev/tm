# tablemate by example: every way to say it

[language.md](language.md) is the language as the LLM sees it: one form for each idiom, to keep the prompt short and unambiguous. The translator accepts more: any form that has a single meaning. This page lists them, need by need, so that a reader (or a later prompt) knows what works. How they are translated is in [library.md](library.md).

Columns use `KNOWN` and `UNKNOWN`. Models label requirements with their exact quoted text,
for example `CONSTRAINT "The Desk goes on the Big truck."`. Repeated blocks must use exactly the same text and may
optionally add `part 1/2` after the quote. The benchmark checks labels against its request;
without the request, the translator treats the quote itself as the requirement identifier.

The examples use one request throughout:

> Three parcels, the Desk (30 kg), the Chair (8 kg) and the Shelf (20 kg), go on two trucks, the Small one (25 kg) and the Big one (60 kg).
> 1. A truck carries no more than its size.
> 2. The Desk goes on the Big truck.
> 3. The Chair and the Shelf travel together.
>
> Goal: hire as few trucks as possible.

## Tables

One row per thing, its data in the same tuple as its name, and what is decided as a chosen column:

```
TABLE parcels
    KNOWN   (Parcel, Kg) IN ((Desk, 30), (Chair, 8), (Shelf, 20))
    UNKNOWN Truck        IN (Small, Big)
```

| form | meaning |
|---|---|
| `KNOWN Col IN (a, b, c)`, `KNOWN Col IN 1..5` | a given column; the rows are every combination of the given columns |
| `KNOWN (C1, C2) IN ((a, 1), (b, 2))` | given columns that go together, one tuple per row |
| `KNOWN (C1 IN 1..2, C2 IN (x, y, z), C3) IN ((5, 7, 4), (6, 0, _))` | a **matrix**: one row of `C3` per value of `C1`, in order, with one value per value of `C2`. It makes the same rows as the tuples `(1, x, 5), (1, y, 7), ...`; a pair with `_` has no row. The values of `C1` and `C2` may also be a `GLOBAL` or a `DOMAIN(t.Col)` |
| `KNOWN (C1, C2, C3) IN (((a, b), 1))` | nested tuples are flattened to match the declared columns |
| `KNOWN (Area, Need, Sites) IN ((1, 2, (A, B, C)), (2, 1, (B)))` | with one item per column already, an inner tuple is a **list** in its cell (`()` is an empty one, a single value a list of one). A list is used after `IN` or `NOT IN` only: `sites[Site IN a.Sites, Open = 1]`, `p.Car IN p.Likes`, `t[...].Sites`; `DOMAIN(areas.Sites)` is all the values in the lists. Not supported: a loop over a cell (loop over the rows it picks, `FOREACH s IN sites[Site IN a.Sites]`), and the list of a row found through a chosen value |
| `KNOWN (Key, A) IN ((a, 1), (b, 2))` and `KNOWN (Key, B) IN ((b, 3), (a, 4))` | join tuple lists on their single shared column; each key must occur exactly once in each list and their key sets must match |
| `KNOWN Col IN name` | the values of `GLOBAL name = (...)` |
| `UNKNOWN Col IN 0..1`, `UNKNOWN Col IN 1..10`, `UNKNOWN Col IN (1, 3, 5)` | a chosen number |
| `UNKNOWN Col IN (Small, Big)`, `UNKNOWN Col IN name` | a chosen name: compared with `=`, `<>`, `IN`, never ordered or added |
| several `TABLE` blocks | one per kind of thing; a table may hold data only (no `UNKNOWN`), as long as another has one |
| `KNOWN (A, B, C) IN ROWS (a, b, c) OF t, ROWS (b, a, c) OF t[...]` | tuples from the rows of a table of data: expressions of its columns by position (`c * 1000`), rows picked by the brackets, duplicates once |
| `KNOWN (C1, C2) IN FILE("data.csv")`, `KNOWN (C1 IN 1..2, C2 IN (x, y, z), C3) IN FILE("costs.csv")` | the same tuples, or the same matrix, from a file: see "Values from a file" |
| `KNOWN Col IN DOMAIN(t.Col2)`, `UNKNOWN Col IN DOMAIN(t[...].Col2)` | the values of a known column of another table |
| `GLOBAL name = (a, b)`, `GLOBAL name = a` | a named list |
| `GLOBAL name = DOMAIN(t[...].Col)` | the values of a known column in the rows a lookup picks, computed once the tables are built (so a `TABLE`'s columns can't use it) |
| `GLOBAL name = e` | a value or an expression for every block (`GLOBAL cap = 35`, `GLOBAL hired = COUNT(...)`): each use reads as `e`, and no loop or `LOCAL` may take the name |

The same request can also be a table of pairs, one row per parcel and truck, with a 0/1 choice:

```
TABLE loads
    KNOWN   (Parcel, Kg) IN ((Desk, 30), (Chair, 8), (Shelf, 20))
    KNOWN   Truck        IN (Small, Big)
    UNKNOWN On           IN 0..1
```

Then "every parcel on exactly one truck" is a requirement of its own (`FOREACH p IN DOMAIN(loads.Parcel) MUSTBE COUNT(loads[Parcel = p, On = 1]) = 1`), where with a chosen name it holds by the table's design.

**Not the same:** `KNOWN Parcel IN (Desk, Chair, Shelf)` and `KNOWN Kg IN (30, 8, 20)` as two columns are a cross product: 9 rows, the Desk at every weight.

### Limits that come from the data

```
GLOBAL days = 6

TABLE transport
    ...
    UNKNOWN Day    IN 1..days
    UNKNOWN Amount IN 0..MAX(zones.Demand)
```

An end of a range is a number, a `GLOBAL` number, or one number of another table's `KNOWN` columns: `MAX`, `MIN`, `SUM` or `COUNT`, or the column of one row, `limits[Name = Oven].Size`; `MAX`, `MIN` or `SUM` of a `GLOBAL` list of numbers; also with `+ - * %` between them. It works wherever a range does: `KNOWN Stop IN 1..COUNT(shops)`, `FOREACH d IN 1..days - 1`. They are computed before the search, so they can't use an `UNKNOWN` column.

In a condition and in brackets, an end may also be a value of a row or a loop: `r.Day IN r.From..r.To`, and the cells around `c`, `cells[X IN c.X - 1..c.X + 1, Y IN c.Y - 1..c.Y + 1]`. There a range is short for two comparisons.

Limits that differ from row to row don't go in an `UNKNOWN` column's range: they are usually a requirement ("lands between its earliest and latest time"), and as a `CONSTRAINT` they can be part of the explanation when there is no plan.

### Values from a file

```
TABLE facilities
    KNOWN (ID, FixedCost, Capacity) IN FILE("facilities.csv")

TABLE transport
    KNOWN (Facility IN 1..10, Zone IN 1..20, Cost) IN FILE("costs.csv")
```

The file is a CSV or, with the extension `.tsv`, has tabs between its values. A CSV may have semicolons instead of commas, as spreadsheets write it in some countries. Its path is relative to the model's directory. For now files work on the command line only, not in the playground.

- **Tuples**: the first line has the columns' names, and each line after it is a tuple. The columns are found by name, in any order, and others in the file are left out. Two lines with the same values are an error.
- **A matrix**: one line per value of the first column and one value per value of the second, and nothing else; or the same with a first line and a first column of labels, which must be the values in the header, in the same order. An empty cell is a pair with no row, as `_`.
- Values are as in a model: whole numbers, and names of one word (letters, digits and `_`). Anything else is an error with the file's line.

## Lookups

A lookup names each column it tests: `parcels[Parcel = Desk]`, `loads[Parcel = Desk, Truck = Big]`. Its tests all hold; they are `= <> < <= > >=`, `IN (...)`, `NOT IN (...)` and `IN 1..5`, with values, loop variables or columns of rows in scope on the right (`Day = x.Day + 1`). The same lookup is one row or several: used as one value (`parcels[Parcel = Desk].Truck`, `LOCAL desk = parcels[Parcel = Desk]`) it must match exactly one row, which the model reports when it runs; inside `SUM`, `COUNT`, `MAX`, `MIN` and as the source of a `FOREACH`, any number. `parcels` alone is all the rows, and `parcels.Kg` the column.

## A total per group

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

Brackets take any condition on the row, not only `Col = value`:

```
seats[Line = 1 OR Kind = Aisle]                              # either
seats[NOT (Line = 1 AND Kind = Aisle)]
seats[ABS(Line - s.Line) + ABS(Place - s.Place) = 1]         # the neighbours of s
legs[From <> To]                                             # two columns of the same row
COUNT(p.Goes = 1 FOR p IN people[towns[Town = p.Town].Far = 1])
```

A bare name is a column of the table in the brackets; `s.Line` is another row's. The row that `FOR` or `FOREACH` names can be written too, `p IN people[p.Age > 17]`, and must be in a lookup or `COUNT` inside the brackets, whose bare names are its own table's. If a name in such a condition is also a loop's, a `LOCAL`'s, a `GLOBAL`'s or a value's, it is an error: rename one. (In `Col = e` the name before the operator is always the column, and a loop's name after it is the loop's: `seats[Line = Line]` works in `FOREACH Line IN 1..3`.) What brackets may test stays the same: known columns, except in aggregates. Looking up another row with the row's own values, as `people` does here, works in `SUM` and `COUNT`; in a `FOREACH`, put it after `WHENEVER`.

A `DOMAIN` can also follow `IN` or `NOT IN` in a lookup's brackets, for a list that differs from row to row. "Area 1 can be covered from sites 1, 2 and 5" is a list in a cell (above), or three rows of a table of pairs, `KNOWN (Area, Site) IN ((1, 1), (1, 2), (1, 5), ...)`, and the lookup collects them: `FOREACH a IN areas`, then `MUSTBE COUNT(sites[Site IN DOMAIN(covers[Area = a.Area].Site), Open = 1]) >= a.Need`. Its own brackets take known values only: a value, a loop variable, a known column of a row.

A table of pairs is also the way to leave something out ("at most one truck", "as many parcels as possible"): with `COUNT(loads[Parcel = p, On = 1]) <= 1`, a parcel may have no truck. List only the pairs that are allowed, and no constraint is needed for the others. A chosen name can have a value of its own for it, `UNKNOWN Truck IN (None, Small, Big)`, but to the solver `None` is a value like the others: `ALLDIFFERENT` lets one row only have it, and a lookup through the column (`trucks[Truck = p.Truck].Size`) finds no row for it, unless `trucks` has one (see [below](#lookups-with-no-row)).

With a table of pairs, the totals are over the 0/1 choice: `SUM(x.Kg * x.On FOR x IN loads[Truck = t])`, or, the same row by row, `SUM(loads[Truck = t].Kg * loads[Truck = t].On)`: columns of one lookup combine row by row inside an aggregate (of two different lookups, they need `FOR`). A `LOCAL` used only inside aggregates names the rows of its lookup: `LOCAL mine = loads[Truck = t]` then `SUM(mine.Kg * mine.On)`, `COUNT(mine)`; or a column, `LOCAL kg = parcels[Truck = t].Kg` then `SUM(kg)`. Used anywhere as one value, a `LOCAL` of a lookup names its one row, as before.

## One value, one row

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

## Two rows

"The Chair and the Shelf travel together":

```
MUSTBE parcels[Parcel = Chair].Truck = parcels[Parcel = Shelf].Truck
```

With pairs: `FOREACH t IN DOMAIN(loads.Truck)`, then `MUSTBE loads[Parcel = Chair, Truck = t].On = loads[Parcel = Shelf, Truck = t].On`.

## Counting what meets a condition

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

An aggregate can also range over pairs of rows from two tables (or twice from the same table): `SUM(x.Kg * t.Size FOR x IN parcels FOR t IN trucks[Truck = x.Truck])` has one term per parcel and its truck, and `COUNT(cond FOR x IN parcels FOR t IN trucks[...])` counts the pairs that meet a condition. The second lookup may use the first row. `MAX` and `MIN` over pairs test given columns only.

## How many rows are chosen

With a 0/1 choice, "the Desk and the Shelf are not both on the Small truck":

```
MUSTBE COUNT(loads[Parcel IN (Desk, Shelf), Truck = Small, On = 1]) <= 1
```
```
MUSTBE SUM(loads[Parcel IN (Desk, Shelf), Truck = Small].On) <= 1
```

Both are solved the same way. "The Chair goes on no truck but the Big one" is `MUSTBE COUNT(loads[Parcel = Chair, Truck <> Big, On = 1]) = 0`. For "every row picked is chosen", say that none is not, `COUNT(loads[..., On = 0]) = 0`, or compare with the number of rows, `COUNT(loads[..., On = 1]) = COUNT(loads[...])`. The same works for any column: `COUNT(parcels[Kg > 25, Truck <> Big]) = 0`.

A `COUNT` whose brackets test known columns only is a number of rows, fixed before the search. A requirement or a goal made only of such numbers (`COUNT(loads[Truck = Small]) <= 1`, with `On = 1` forgotten) is an error that names the column to test; next to something chosen they are fine.

## All different

"Every parcel on a truck of its own":

```
MUSTBE ALLDIFFERENT(parcels.Truck)
```
```
FOREACH t IN DOMAIN(parcels.Truck)
MUSTBE COUNT(parcels[Truck = t]) <= 1
```
```
FOREACH p IN parcels
FOREACH q IN parcels[Parcel <> p.Parcel]
MUSTBE p.Truck <> q.Truck
```

`ALLDIFFERENT` takes one chosen column of the rows that known tests pick (`ALLDIFFERENT(t[Day = d].Col)`, or a `LOCAL` that names the column). On its own in a `MUSTBE` it is also the strongest for the solver, which sees at once that three parcels can't have two trucks. It is a condition like the others, with `AND`, `OR`, `NOT` and `WHENEVER`. A sum doesn't say it: `SUM(t.Order) = 6` for three rows in 1..3 also allows 2, 2, 2.

## Distances

`ABS(e)` is the absolute value: `MINIMIZE SUM(ABS(x.Day - x.Due) FOR x IN tasks)`; `MAX(x.Day - x.Due, x.Due - x.Day)` is the same, solved more slowly. When early and late have different costs, use `MAX(0, ...)` for each side.

## Remainders: odd, even, every third, round a circle

`n % m` is what is left of `n` divided by `m`:

```
MUSTBE COUNT(seats[Table = t, Taken = 1]) % 2 = 0                     # an even number at each table
FOREACH d IN days[Day % 7 = 0]                                       # every seventh day
MUSTBE seats[Seat = s.Seat % 8 + 1].Team <> s.Team                   # the next of 8 seats round a table, from 1
MUSTBE seats[Seat = (s.Seat + 1) % 8].Team <> s.Team                 # the same, numbered from 0
```

`m` is known and positive: a number, a `GLOBAL`, a loop variable, a `KNOWN` column of a row, or one number of a table, `COUNT(seats)`. The result goes from 0 to `m - 1`, also for a negative `n`: `-1 % 8` is 7, so `(s.Seat - 1) % 8` is the seat before, numbered from 0. (Some languages, MiniZinc among them, give -1.) `%` is read like `*`, before `+` and `-`. There is no division.

## How many groups meet a condition

"Hire as few trucks as possible", with the trucks with any load as the hired ones:

```
MINIMIZE COUNT(SUM(parcels[Truck = t].Kg) > 0 FOR t IN DOMAIN(parcels.Truck))
```
```
MINIMIZE SUM((SUM(parcels[Truck = t].Kg) > 0) FOR t IN (Small, Big))
```

Aggregates go over the rows of a lookup or over values: a `DOMAIN`, a list (`(Small, Big)`, `1..5`) or a `GLOBAL`.

## A thing's own row

When a truck has data or a decision of its own, it gets a table, and a parcel looks its truck's row up through its chosen `Truck`. "A parcel only goes on a hired truck":

```
TABLE trucks
    KNOWN   (Truck, Size) IN ((Small, 25), (Big, 60))
    UNKNOWN  Hired         IN 0..1

# 1. A parcel only goes on a hired truck.
FOREACH p IN parcels
MUSTBE trucks[Truck = p.Truck].Hired = 1
```
```
FOREACH truck IN trucks
FOREACH p IN parcels
MUSTBE truck.Hired = 1 WHENEVER p.Truck = truck.Truck
```
```
FOREACH truck IN trucks
MUSTBE truck.Hired = 1 OR COUNT(parcels[Truck = truck.Truck]) = 0
```

`trucks[Truck = p.Truck]` finds the row the parcel's chosen truck points to: the row's numbers (`Size`) and choices (`Hired`) follow the solver's choice. Its names other than the key can't be used, since they aren't known before the solver chooses. The keys must be different within the rows the rest of the lookup picks. Several keys find a row by a combination: `legs[From = a.Shop, To = b.Shop].Km`, the distance between two chosen stops.

<a id="lookups-with-no-row"></a>If the chosen value has no row (`p.Truck` can be `None`, and `trucks` has no `None`), a test on the row fails, and only that test: `MUSTBE trucks[Truck = p.Truck].Size >= p.Kg WHENEVER p.Truck <> None` leaves a parcel with no truck alone, while the same `MUSTBE` without its `WHENEVER` rules `None` out. `NOT` of such a test holds. In a sum, a `MAX` or `MIN`, or an objective, a missing row has no number, and a value with no row is an error: give the table a row for it (`(None, 0)`), or sum over the others, `SUM(trucks[Truck = p.Truck].Cost FOR p IN parcels[Truck <> None])`. With several keys, a combination with no row (`legs` from a shop to itself) is ruled out there instead.

**Each, or all together.** "A parcel fits in its truck" is about each parcel, `FOREACH p IN parcels MUSTBE p.Kg <= trucks[Truck = p.Truck].Size`; "a truck carries no more than its size" is about all its parcels together:

```
FOREACH truck IN trucks
MUSTBE SUM(parcels[Truck = truck.Truck].Kg) <= truck.Size
```

The two differ: the Chair (8) and the Shelf (20) each fit in the Small truck (25), but not together. Multiplying by the choice, `<= truck.Size * truck.Hired`, says both "no more than its size" and "nothing unless hired".

Then "hire as few trucks as possible" is `MINIMIZE SUM(trucks.Hired)`.

## Conditions on chosen values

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

## A number that depends on a condition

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

## Loops

A `FOREACH` line has one loop. For several, write a `FOREACH` line for each, together, before the statements they repeat; they nest, and each may use the names before it:

```
FOREACH t IN trucks
FOREACH p IN parcels[Kg > t.Size]
MUSTBE p.Truck <> t.Truck
```

A `FOREACH` may also come after a statement. It goes inside the loops before it, once for each of their rows, except those that have ended: a loop ends when a new one takes its name, or when nothing from there on uses its row (or a `LOCAL` written in it).

```
CONSTRAINT "At least 2 people on every shift, and nobody on more than 3."
    FOREACH s IN DOMAIN(rota.Shift)
    MUSTBE COUNT(rota[Shift = s, Works = 1]) >= 2
    FOREACH p IN DOMAIN(rota.Person)                # s is not used any more: a loop of its own
    MUSTBE COUNT(rota[Person = p, Works = 1]) <= 3
```
 Inside an aggregate, pairs repeat `FOR` in the same way: `SUM(e FOR x IN a FOR y IN b[...])`.

## The goal

`OBJECTIVE "Hire as few trucks as possible."` carries the goal's text, as a `CONSTRAINT` does, then its statements, ending with `MINIMIZE e` or `MAXIMIZE e`. The text is required; it is shown with the value of the best plan.

## The plan

`ANSWER t` (or `ANSWER t1, t2`), right after the tables, names the tables that hold the plan. The UI shows them first and folds the others away, and the check against gold reads only them. Without an `ANSWER`, every table is shown, and the check guesses.

A requirement that the tables already make hold needs no statements: with `UNKNOWN Truck IN (Small, Big)`, "every parcel on exactly one truck" is a `CONSTRAINT` with only a comment, `# each parcel has one row, and one Truck`. The block can also be left out; with it, a reader sees that the requirement wasn't forgotten.

## Spelling

Keywords are upper case only. A keyword in another case is an error naming the keyword where the keyword belongs: `in`, `For`, `and`… anywhere; `Constraint`, `Foreach`, `Known`… first on a line; `count(`, `Sum(`, `abs(`… before a parenthesis. Elsewhere such a word is a name: a column `Count`, a guard `Max`, a `Table` to pack. `!=` is read as `<>`. Numbers are whole, with no division: scale a comparison instead (`0.5 * x <= 20` is `5 * x <= 200`); a value that depends on a condition is `a * (c) + b * (NOT c)`, and the amount past a limit `MAX(0, x - limit)`: there is no `IF`. Names are one word (`Facility1`, not `Facility 1`), and every test in brackets names its column (`t[Facility = x.Source]`, not `t[x.Source]`); each of these mistakes has its own error message. Line breaks and indentation don't matter. `COUNT(x IN ...)` and `SUM(x IN ...)` without `FOR` are errors that say what to write.
