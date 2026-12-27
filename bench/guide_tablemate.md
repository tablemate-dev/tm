# The tablemate language

tablemate states a problem as a **table**. A `KNOWN` column contains facts fixed in advance. An `UNKNOWN` column contains values the solver must determine so that every requirement holds. Each requirement becomes a `CONSTRAINT` block labelled with its exact text. A goal becomes the `OBJECTIVE`, labelled with its text too.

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

CONSTRAINT "Every shift needs someone."
    FOREACH s IN DOMAIN(rota.Shift)
    MUSTBE COUNT(rota[Shift = s, Works = 1]) >= 1

CONSTRAINT "Wyn can't work on Tuesday."
    FOREACH wyn IN rota[Person = Wyn, Day = 2]
    MUSTBE wyn.Works = 0

CONSTRAINT "Nobody works more than 2 shifts."
    FOREACH p IN DOMAIN(rota.Person)
    MUSTBE COUNT(rota[Person = p, Works = 1]) <= 2

OBJECTIVE "As few shifts as possible for Vera."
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
OBJECTIVE "The lowest total fee of the trucks that carry a parcel."
    MINIMIZE SUM(t.Fee * (COUNT(parcels[Truck = t.Truck]) > 0) FOR t IN trucks)
```
If you do declare such a column, tie it with an `=`, for every row, in the `CONSTRAINT` it belongs to:
```
CONSTRAINT "A truck is used if it carries a parcel."
    FOREACH t IN trucks
    MUSTBE t.Used = (COUNT(parcels[Truck = t.Truck]) > 0)
```

**4. What must hold?** Each requirement becomes a `MUSTBE`. Leave a block without statements only when **no choice of values could break the requirement** (each parcel has one row and one `Truck`, so it goes in one truck). "Handled in the objective" is no reason for a limit, and neither is "it follows from the order": if you can think of values that break it, write the `MUSTBE`. But don't state what the rows already say: `MUSTBE COUNT(parcels[Parcel = p]) = 1` has nothing to choose, and is an error. A sentence that only gives data, or says what counts in the goal, needs no `MUSTBE` either. Write also what the request takes for granted, in the block it belongs to: every job gets somebody; two talks in one room don't overlap; what is left this month is what was left last month, plus what is made, minus what is used.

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
| `    KNOWN (C1 IN 1..2, C2 IN (x, y, z), C3) IN ((5, 7, 4), (6, 0, _))` | a matrix, for a value of every pair, such as a table of costs: one row of `C3` per value of `C1`, with one value per value of `C2`; the same as the tuples `(1, x, 5), (1, y, 7), ...`; `_` where a pair has none |
| `    KNOWN (C1, C2) IN FILE("data.csv")` | the tuples, or a matrix's rows, from a CSV file: only when the request names the file; data given in the request is written in the model |
| `    KNOWN Col IN name` | a known column with the values of a `GLOBAL` |
| `    KNOWN (C1, C2) IN name` | known columns whose values go together, from a `GLOBAL` of tuples; also a matrix's rows, `KNOWN (C1 IN 1..2, C2 IN (x, y, z), C3) IN name` |
| `    KNOWN (C1, C2) IN ROWS (a, b) OF t, ROWS (b, a) OF t[...]` | known columns whose tuples come from the rows of a table of data: one expression of its columns per declared column (`b`, `Km * 1000`), by position; the brackets pick rows; duplicate rows count once |
| `    UNKNOWN Col IN 0..1` | an integer column the solver determines for every row |
| `    UNKNOWN Col IN 0..MAX(t.Col2)` | any range `a..b` may take its ends from `GLOBAL` numbers (`1..days`, `1..days - 1`) or from known columns of another table, with `MAX`, `MIN`, `SUM`, `COUNT`; in a condition and in brackets, also from a row (`cells[X IN c.X - 1..c.X + 1]`) |
| `    UNKNOWN Col IN (Van1, Van2, Van3)` | a name the solver determines; compare it with `=`, `<>` or `IN` |
| `    UNKNOWN Col IN DOMAIN(t.Col2)` | one of the values of a known column of another table (also for `KNOWN`; also `DOMAIN(t[...].Col2)`) |
| `GLOBAL name = (v1, v2, ...)` | a named group the request talks about (`seniors`), for `IN name`; optional. Also `GLOBAL name = DOMAIN(t[...].Col)`, the values of a known column in the rows a lookup picks (not for a `TABLE`'s own columns) |
| `GLOBAL name = ((a, 1), (b, 2), ...)` | the data of a table, kept apart from it: tuples, a matrix's rows, or `FILE("data.csv")`; only for `KNOWN (C1, C2) IN name`. Anywhere else, look the data up in the table |
| `GLOBAL name = e` | names a value or an expression for every block: a number (`GLOBAL cap = 35`), or what the solver decides (`GLOBAL hired = COUNT(...)`); each use reads as `e` |
| `ANSWER t` | the table that holds the plan (`ANSWER t1, t2` for several); its rows are what the solver reports |
| `CONSTRAINT "exact requirement text"` | a requirement, followed by statements; none only if no choice of values could break it |
| `OBJECTIVE "exact goal text"` | only if the request has a goal: statements ending with `MINIMIZE e` or `MAXIMIZE e` |

Write the blocks in this order: the `GLOBAL`s that list values, the `TABLE`s, the `ANSWER`, the other `GLOBAL`s, the `CONSTRAINT`s, the `OBJECTIVE`.

Every requirement needs a `CONSTRAINT` block with its exact text, without its number, in double quotes; so does the goal, in the `OBJECTIVE`. Escape double quotes as `\"` and backslashes as `\\`. For independent statements or loops use several blocks, repeating the exact same text; optionally append `part 1/2`, `part 2/2` outside the quotes. They all hold. A block for a requirement that the tables make impossible to break has no statements, only a comment that says why, `# each box has one row, and its Van is one van`; or leave the block out.

## Lookups

A **lookup** picks rows by their values, naming each column: `rota[Person = Zed, Shift = MonAM]`. All the tests in the brackets hold; a test is `Col = e`, `Col <> e`, `Col < e` (and `<= > >=`), `Col IN (v1, v2)`, `Col NOT IN (...)`, `Col IN 1..3` or `Col IN DOMAIN(u[...].Col2)` (the values another table lists) or `Col IN r.Col2` (the list in a cell of the row `r`), where `e` may be a value (`Zed`, `2`), a loop variable, or a column of a row in scope (`x.Day + 1`). `rota` alone is all its rows.

A test may also be any other condition on the row, with `OR`, `NOT`, `ABS` and `+ - * %`: `rota[Shift = MonAM OR Person = Zed]`, `seats[ABS(Line - s.Line) + ABS(Place - s.Place) = 1]`. A bare name in it is the table's own column; other rows are written `s.Col`. There is no `WHERE`.

| form | value |
|---|---|
| `t[...].Col` | the row's value of `Col`, when the lookup is used as one value: it must match exactly one row |
| `t.Col` | the column, all rows |
| `DOMAIN(t.Col)` | the values the column can take: the different values of a known column, the declared values of an unknown one |
| `DOMAIN(t[...].Col)` | the values of a known column in the rows the lookup picks (its tests on known columns, with fixed values; in a lookup's brackets, also with a loop variable or a known column of a row: `COUNT(sites[Site IN DOMAIN(covers[Area = a.Area].Site), Open = 1]) >= a.Need`) |

## Statements

| statement | meaning |
|---|---|
| `FOREACH r IN t[...]` | every statement after it, to the end of the block, for each row of the lookup, as `r` |
| `FOREACH v IN DOMAIN(t.Col)` | the same, for each value; also `IN (v1, v2, ...)`, `IN 1..5` or `IN name` (a `GLOBAL`) |
| `FOREACH a IN ...` then `FOREACH b IN ...` | one `FOREACH` line per loop, one after the other: for each combination; a later source may use the names before it (`FOREACH b IN t[Day = a.Day]`) |
| `LOCAL r = t[...]` | names the one row of a lookup, as `r`, for the statements after it; used only inside aggregates (`SUM(r.Col)`, `COUNT(r)`, `FOR x IN r`), it names all the rows the lookup picks |
| `LOCAL name = e` | names the value of `e` (a `SUM`, `d.Day + 1`) for the statements after it; `LOCAL z = t[...].Col` used only inside aggregates (`SUM(z)`) names the column |
| `MUSTBE cond` | a requirement on chosen values |
| `MUSTBE cond WHENEVER cond2` | the requirement `cond`, only when `cond2` holds: a condition on chosen values; one `WHENEVER`, at the end |
| `MINIMIZE e`, `MAXIMIZE e` | the goal; last statement of the `OBJECTIVE` |

A `FOREACH` applies to **every statement after it, to the end of the block**, like "for each" in a sentence. To loop over several things, write one `FOREACH` line for each, together, before the statements they repeat. A `FOREACH` after a statement goes inside the loops before it when it, or what follows, uses their rows; otherwise, or if it takes a loop's name again, that loop has ended and it starts a new one. Each loop variable and `LOCAL` needs a new name, not a table's.

A row is used as `r.Col`. In conditions: `= <> < <= > >=`, `AND`, `OR`, `NOT`, `x IN (v1, v2)`, `x NOT IN (...)`, `x IN 1..3`, and `+ - *`, `ABS(e)`, the absolute value, and `n % 2`, the remainder of a division, on numbers. `n % 2 = 1` says that `n` is odd, and `s.Place % 6 + 1` is the place after `s.Place` in a circle of six, numbered from 1. What follows `%` is known and positive, and the result goes from 0 to one less, also when `n` is negative: `-1 % 6` is 5. Use parentheses to group. A condition in parentheses is also a number, 1 if it holds and 0 if not: `(load > 0)`. A number that depends on a condition is `(IF c THEN a ELSE b)`, always with its `ELSE` and in parentheses: `x.Pay * (IF x.Part = night THEN 2 ELSE 1)`, `(IF r.Day = 1 THEN 0 ELSE stock[Day = r.Day - 1].Left)`; for several cases, `ELSE IF c2 THEN ...`. `IF` is never a statement: a requirement that holds only sometimes is `MUSTBE ... WHENEVER ...`.

How many rows have a value is a number to compare: `COUNT(t[..., Col = v]) = n`, `>= n` for at least, `<= n` for at most. None of them has it: `COUNT(t[..., Col = v]) = 0`. All of them have it: none has another, `COUNT(t[..., Col <> v]) = 0`. A chosen column always goes in the brackets with its value, `COUNT(rota[Shift = s, Works = 1])`: without it, `COUNT(rota[Shift = s])` is how many rows there are, chosen or not. `COUNT(...) <= 1` over two rows allows neither or either one, and forbids only both.

`ALLDIFFERENT(t[...].Col)` is a condition: the rows of the lookup all have different values of `Col`, a chosen column. Its brackets test known columns only. For two rows, `a.Col <> b.Col` is enough.

## Aggregates

| aggregate | value |
|---|---|
| `SUM(t[...].Col)`, `MAX(t[...].Col)`, `MIN(t[...].Col)` | the sum, the largest, the smallest value of a column in the rows of a lookup |
| `SUM(t[...].A * t[...].B)`, `MAX`, `MIN` | of the columns of one lookup combined row by row, as `SUM(x.A * x.B FOR x IN t[...])`; columns of two different lookups need `FOR` |
| `COUNT(t[...])` | how many rows the lookup picks |
| `SUM(e FOR x IN t[...])`, `MAX(...)`, `MIN(...)` | of an expression of each row: `SUM(x.Hours * x.Does FOR x IN jobs)` |
| `COUNT(cond FOR x IN t[...])` | how many rows meet a condition |
| `SUM(e FOR v IN DOMAIN(t.Col))`, `MAX`, `MIN`, `COUNT(cond FOR v IN ...)` | over values: a `DOMAIN`, a list `(Van1, Van2)`, `1..5` or a `GLOBAL` |
| `SUM(e FOR x IN a[...] FOR y IN b[...])`, `COUNT(cond FOR ... FOR ...)` | over pairs of rows of two tables (or twice the same); `b`'s lookup may use `x` |
| `MAX(e1, e2, ...)`, `MIN(e1, e2, ...)` | of a few values |

A lookup inside an aggregate may test unknown columns: the row then counts only when the test holds, as the solver decides (`SUM(boxes[Van = Van1].Kg)`, the load of Van1). An aggregate's expression may look rows up with its own row or value: `SUM(legs[From = stops[Stop = i].Shop, To = stops[Stop = i + 1].Shop].Km FOR i IN 1..4)` adds up the legs between consecutive stops.

## Known and unknown

- `MUSTBE` must constrain an `UNKNOWN` column. It may also test `KNOWN` ones: `r.Day = 1 OR r.Works = 0`.
- A lookup used as one value (`t[...].Col`, `LOCAL r = t[...]`) picks one row. Its brackets test **KNOWN** columns (`rota[Person = Zed, Shift = MonAM]`); or a known column against an unknown value, to find the row that value points to (`trucks[Truck = p.Truck]`); or the row's own **UNKNOWN** column against known values (`stops[Shop = Baker].Stop`, the stop at which Baker is): then exactly one row must pass, as the solver decides. A row found through an unknown value has all its columns depending on the solver. Inside `SUM`, `COUNT`, `MAX` and `MIN`, a lookup may test unknown columns.
- The lookup of a `FOREACH` picks rows by **KNOWN** columns. For a requirement that holds only when an unknown value is something, write the requirement, then the condition after `WHENEVER`: `MUSTBE zed.Day <> 1 WHENEVER zed.Works = 1`.
- In a lookup, a bare word after the test is a value (`Person = Wyn`), unless it is a loop variable or a column of the table (`legs[From <> To]`).

## Idioms

Write each requirement's exact text in its `CONSTRAINT` line, and check that every condition in it (who, which shifts, how many) is in the block, and nothing from another requirement. Name each row after what it stands for (`wyn`, `late`, `parcel`), with a short name of its own inside an aggregate (`x`).

### Yes or no for each pair

**One row, some rows, "only".** Look up one row and constrain it; or pick the rows in a `FOREACH`, with every word of the requirement in the lookup. "Only" some means that the others are 0.
```
CONSTRAINT "Zed must work Monday morning."
    MUSTBE rota[Person = Zed, Shift = MonAM].Works = 1

CONSTRAINT "Wyn can't work on Tuesday."
    FOREACH wyn IN rota[Person = Wyn, Day = 2]
    MUSTBE wyn.Works = 0

CONSTRAINT "Zed only works mornings."
    FOREACH zed IN rota[Person = Zed, Part <> am]
    MUSTBE zed.Works = 0
```

**How many, per group.** Loop over the groups' values with `DOMAIN`, and `COUNT` the rows of each group that are chosen. A kind of thing goes in the lookup.
```
CONSTRAINT "Every afternoon shift needs two people."
    FOREACH s IN DOMAIN(rota[Part = pm].Shift)
    MUSTBE COUNT(rota[Shift = s, Works = 1]) = 2

CONSTRAINT "Nobody works twice on the same day."
    FOREACH p IN DOMAIN(rota.Person)
    FOREACH d IN DOMAIN(rota.Day)
    MUSTBE COUNT(rota[Person = p, Day = d, Works = 1]) <= 1

CONSTRAINT "Every shift needs Vera or Zed."
    FOREACH s IN DOMAIN(rota.Shift)
    MUSTBE COUNT(rota[Shift = s, Person IN (Vera, Zed), Works = 1]) >= 1

CONSTRAINT "Monday morning needs more people than Monday afternoon."
    MUSTBE COUNT(rota[Shift = MonAM, Works = 1]) > COUNT(rota[Shift = MonPM, Works = 1])
```

**Two rows together.** Put both in one lookup and count them; or loop over one, look the other up, and relate them.
```
CONSTRAINT "Vera and Wyn never work the same shift."
    FOREACH s IN DOMAIN(rota.Shift)
    MUSTBE COUNT(rota[Person IN (Vera, Wyn), Shift = s, Works = 1]) <= 1

CONSTRAINT "Vera and Wyn always work together."
    FOREACH vera IN rota[Person = Vera]
    MUSTBE vera.Works = rota[Person = Wyn, Shift = vera.Shift].Works

CONSTRAINT "Nobody works the Monday afternoon and then the Tuesday morning."
    FOREACH p IN DOMAIN(rota.Person)
    MUSTBE COUNT(rota[Person = p, Shift IN (MonPM, TueAM), Works = 1]) <= 1
```

**The next day, every day.** Give the table a numbered column, and look the next row up with `+ 1`. Leave out the rows that have no next one: a lookup used as one value needs exactly one row.
```
CONSTRAINT "Nobody works an afternoon and then the next morning."
    FOREACH late IN rota[Part = pm, Day < 2]
    MUSTBE rota[Person = late.Person, Day = late.Day + 1, Part = am].Works = 0 WHENEVER late.Works = 1
```

**Values in increasing order.** Number the places in a `KNOWN` column, and let the solver choose the value of each: one statement compares every row with the next. The last one has no next row, so nothing is required of it. With two groups, each in order, add `Group = t.Group` to the brackets.
```
TABLE tickets
    KNOWN   (Ticket, Step) IN ((Child, 1), (Student, 2), (Adult, 3), (Premium, 4))
    UNKNOWN Price          IN 5..40

CONSTRAINT "Each ticket costs at least 3 more than the one before."
    FOREACH t IN tickets
    FOREACH next IN tickets[Step = t.Step + 1]
    MUSTBE next.Price >= t.Price + 3
```

**Only the allowed pairs, and maybe none.** One row per pair that is allowed; the others don't exist. "At most one" is `<= 1`; if each must get one, `= 1`.
```
# One row per guest and room they like.
TABLE stays
    KNOWN   (Guest, Room) IN ((Ann, 1), (Ann, 2), (Bob, 2), (Cy, 2))
    UNKNOWN Happens       IN 0..1

CONSTRAINT "A guest gets at most one room."
    FOREACH g IN DOMAIN(stays.Guest)
    MUSTBE COUNT(stays[Guest = g, Happens = 1]) <= 1

CONSTRAINT "A room takes at most one guest."
    FOREACH r IN DOMAIN(stays.Room)
    MUSTBE COUNT(stays[Room = r, Happens = 1]) <= 1

OBJECTIVE "As many guests as possible get a room."
    MAXIMIZE COUNT(stays[Happens = 1])
```

**A shortage that costs.** When the request puts a price on what is missing, falling short is allowed: count it in the goal, and don't require the full number.
```
TABLE needs
    KNOWN (Shift, Need) IN ((MonAM, 2), (MonPM, 1), (TueAM, 1), (TuePM, 2))

OBJECTIVE "The lowest cost: each person missing from a shift costs 50, each shift worked 8."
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

CONSTRAINT "A truck carries at most its size."
    FOREACH t IN trucks
    MUSTBE SUM(parcels[Truck = t.Truck].Kg) <= t.Size

CONSTRAINT "The Desk goes in the Big truck."
    MUSTBE parcels[Parcel = Desk].Truck = Big

CONSTRAINT "A parcel on the Small truck weighs at most 25 kg."
    FOREACH p IN parcels
    MUSTBE p.Kg <= 25 WHENEVER p.Truck = Small

OBJECTIVE "The lowest total fee of the trucks that carry a parcel."
    MINIMIZE SUM(t.Fee * (COUNT(parcels[Truck = t.Truck]) > 0) FOR t IN trucks)
```
Or, when the goal is the number of trucks:
```
OBJECTIVE "As few trucks as possible."
    MINIMIZE COUNT(COUNT(parcels[Truck = t.Truck]) > 0 FOR t IN trucks)
```

**A cost for each thing and place.** One row per pair, looked up with the choice.
```
TABLE costs
    KNOWN (Parcel, Truck, Cost) IN ((Desk, Small, 9), (Desk, Big, 6), (Chair, Small, 3),
                                    (Chair, Big, 4), (Shelf, Small, 5), (Shelf, Big, 5))

OBJECTIVE "The lowest total cost."
    MINIMIZE SUM(costs[Parcel = p.Parcel, Truck = p.Truck].Cost FOR p IN parcels)
```

**Lists that go with things.** When the request repeats a sentence with other names and numbers ("Area 1 needs 2 of the sites A, B and C. Area 2 needs 1 of the sites B and D. ..."), those are data: a table with a list in a cell, and the requirement once, in a loop. A list goes after `IN`, never before it.
```
TABLE sites
    KNOWN   (Site, Cost) IN ((A, 4), (B, 2), (C, 3), (D, 5))
    UNKNOWN Open         IN 0..1

TABLE areas
    KNOWN (Area, Need, Sites) IN ((1, 2, (A, B, C)), (2, 1, (B, D)))

CONSTRAINT "Each area is served by as many of its sites as it needs."
    FOREACH a IN areas
    MUSTBE COUNT(sites[Site IN a.Sites, Open = 1]) >= a.Need
```
The other way round, the rows whose list holds a value: write the value first, in a condition. `DOMAIN` of a column of lists is all the values in them.
```
TABLE courses
    KNOWN   (Course, Topics) IN ((Basics, (law, tax)), (Plus, (tax, audit)), (Full, (law, tax, audit)))
    UNKNOWN Taken            IN 0..1

CONSTRAINT "Every topic is in at least one course that is taken."
    FOREACH t IN DOMAIN(courses.Topics)
    MUSTBE COUNT(t IN x.Topics AND x.Taken = 1 FOR x IN courses) >= 1
```

### Times and order

**Dates.** One row per task, with a chosen `Day`.
```
CONSTRAINT "The review comes before the print, and the print is on a different day from the layout."
    MUSTBE tasks[Task = Review].Day < tasks[Task = Print].Day AND tasks[Task = Print].Day <> tasks[Task = Layout].Day

CONSTRAINT "At most two tasks a day."
    FOREACH d IN DOMAIN(tasks.Day)
    MUSTBE COUNT(tasks[Day = d]) <= 2

CONSTRAINT "Every task is on a different day."
    MUSTBE ALLDIFFERENT(tasks.Day)
```

**One at a time, in an order to choose.** Of two things that share a room or a machine, one ends before the other starts: an `OR` with both orders. A condition for each order, `WHENEVER a.Start < b.Start`, isn't enough: both could start at the same time.
```
TABLE talks
    KNOWN   (Talk, Minutes) IN ((Opening, 40), (Demo, 20), (Panel, 30))
    UNKNOWN Start           IN 0..120

CONSTRAINT "The talks share one room."
    FOREACH a IN talks
    FOREACH b IN talks[Talk <> a.Talk]
    MUSTBE a.Start + a.Minutes <= b.Start OR b.Start + b.Minutes <= a.Start

OBJECTIVE "End as early as possible."
    MINIMIZE MAX(x.Start + x.Minutes FOR x IN talks)
```

**A cost only past a limit** (early or late, over or under). `MAX(0, ...)` is the amount past it, and 0 on the other side; at one rate either way, `ABS(x.Day - x.Due)`.
```
TABLE tasks
    KNOWN   (Task, Due, EarlyCost, LateCost) IN ((Review, 3, 1, 5), (Print, 5, 2, 9))
    UNKNOWN Day IN 1..7

OBJECTIVE "The lowest total cost of being early or late."
    MINIMIZE SUM(x.EarlyCost * MAX(0, x.Due - x.Day) + x.LateCost * MAX(0, x.Day - x.Due) FOR x IN tasks)
```

**What is left from one period to the next.** One row per period; one statement ties each period to the one before, and the first to the start.
```
TABLE months
    KNOWN   (Month, Need, Price) IN ((1, 30, 5), (2, 50, 7), (3, 20, 9))
    UNKNOWN Made                 IN 0..60
    UNKNOWN Left                 IN 0..40

CONSTRAINT "The need of each month is met; 10 are there at the start."
    FOREACH m IN months
    MUSTBE m.Left = (IF m.Month = 1 THEN 10 ELSE months[Month = m.Month - 1].Left) + m.Made - m.Need

CONSTRAINT "Nothing is left at the end."
    MUSTBE months[Month = 3].Left = 0

OBJECTIVE "The lowest cost: each piece costs its month's price, and 2 for each month it is kept."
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

CONSTRAINT "The van visits each shop once."
    MUSTBE ALLDIFFERENT(stops.Shop)

CONSTRAINT "The van starts and ends at the Yard."
    # the Yard is not a stop: the route goes from it to stop 1 and back from stop 3

CONSTRAINT "Baker comes before Cook."
    MUSTBE stops[Shop = Baker].Stop < stops[Shop = Cook].Stop

OBJECTIVE "The shortest route."
    MINIMIZE legs[From = Yard, To = stops[Stop = 1].Shop].Km
           + SUM(legs[From = stops[Stop = i].Shop, To = stops[Stop = i + 1].Shop].Km FOR i IN 1..2)
           + legs[From = stops[Stop = 3].Shop, To = Yard].Km
```

## Common mistakes

| wrong | right |
|---|---|
| `GLOBAL hours = (3, 2, 1)` and then `hours[2]` | a table, `KNOWN (Task, Hours) IN (...)`, and `jobs[Task = Sand].Hours`: nothing is looked up by its position |
| `rota[p, s]` | `rota[Person = p, Shift = s]` |
| `FOR x IN jobs WHERE x.Task = Paint` | `FOR x IN jobs[Task = Paint]`: brackets pick the rows |
| `cells[(X, Y) <> (c.X, c.Y)]` | `cells[X <> c.X OR Y <> c.Y]`: one value at a time |
| `parcels.Kg <= 30`, for each parcel | `FOREACH p IN parcels`, `MUSTBE p.Kg <= 30` |
| `a => b`, `a -> b`, `IF a THEN MUSTBE b` | `MUSTBE b WHENEVER a` |
| `0.5 * x <= 20`, `x / 2 <= 20` | `x <= 40`; there are no decimals and no division (but `x % 2` is the remainder) |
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

  CONSTRAINT "No more than 4 hours of work a day."
      FOREACH d IN DOMAIN(jobs.Day)
      MUSTBE SUM(x.Hours * x.Does FOR x IN jobs[Day = d]) <= 4
  ```
  Separate columns, `KNOWN Task IN (Paint, Sand, Varnish)` and `KNOWN Hours IN (3, 2, 1)`, would be a **cross product**: a row for every task with every number of hours, 9 rows instead of 3, and Paint would also take 1 hour.
