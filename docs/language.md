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
| `    KNOWN (C1, C2) IN ROWS (a, b) OF t, ROWS (b, a) OF t[...]` | known columns whose tuples come from the rows of a table of data: one expression of its columns per declared column (`b`, `Km * 1000`), by position; the brackets pick rows; duplicate rows count once |
| `    UNKNOWN Col IN 0..1` | an integer column the solver determines for every row |
| `    UNKNOWN Col IN 0..MAX(t.Col2)` | any range `a..b` may take its ends from `GLOBAL` numbers (`1..days`, `1..days - 1`) or from known columns of another table, with `MAX`, `MIN`, `SUM`, `COUNT`; in a condition and in brackets, also from a row (`cells[X IN c.X - 1..c.X + 1]`) |
| `    UNKNOWN Col IN (Van1, Van2, Van3)` | a name the solver determines; compare it with `=`, `<>` or `IN` |
| `    UNKNOWN Col IN DOMAIN(t.Col2)` | one of the values of a known column of another table (also for `KNOWN`; also `DOMAIN(t[...].Col2)`) |
| `GLOBAL name = (v1, v2, ...)` | a named group the request talks about (`seniors`), for `IN name`; optional. Also `GLOBAL name = DOMAIN(t[...].Col)`, the values of a known column in the rows a lookup picks (not for a `TABLE`'s own columns) |
| `GLOBAL name = e` | names a value or an expression for every block: a number (`GLOBAL cap = 35`), or what the solver decides (`GLOBAL hired = COUNT(...)`); each use reads as `e` |
| `ANSWER t` | the table that holds the plan (`ANSWER t1, t2` for several); its rows are what the solver reports |
| `CONSTRAINT "exact requirement text"` | a requirement, followed by statements |
| `    HOLDS "reason"` | instead of statements: the requirement holds by the tables' design, for this reason |
| `OBJECTIVE "exact goal text"` | only if the request has a goal: statements ending with `MINIMIZE e` or `MAXIMIZE e` |

Write the blocks in this order: the `GLOBAL`s that list values, the `TABLE`s, the `ANSWER`, the other `GLOBAL`s, the `CONSTRAINT`s, the `OBJECTIVE`.

Every requirement needs a `CONSTRAINT` block with its exact text, without its number, in double quotes; so does the goal, in the `OBJECTIVE`. Escape double quotes as `\"` and backslashes as `\\`. For independent statements or loops use several blocks, repeating the exact same text; optionally append `part 1/2`, `part 2/2` outside the quotes. They all hold. When the tables already make a requirement hold (each box has one row and one van, so it goes in exactly one van), its block says so with a reason instead of statements: `HOLDS "each box has one row, and its Van is one van"`. A block is never empty.

## Lookups

A **lookup** picks rows by their values, naming each column: `rota[Person = Zed, Shift = MonAM]`. All the tests in the brackets hold; a test is `Col = e`, `Col <> e`, `Col < e` (and `<= > >=`), `Col IN (v1, v2)`, `Col NOT IN (...)`, `Col IN 1..3` or `Col IN DOMAIN(u[...].Col2)` (the values another table lists) or `Col IN r.Col2` (the list in a cell of the row `r`), where `e` may be a value (`Zed`, `2`), a loop variable, or a column of a row in scope (`x.Day + 1`). `rota` alone is all its rows.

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

A row is used as `r.Col`. In conditions: `= <> < <= > >=`, `AND`, `OR`, `NOT`, `x IN (v1, v2)`, `x NOT IN (...)`, `x IN 1..3`, and `+ - *` and `ABS(e)`, the absolute value, on numbers. Use parentheses to group. A condition in parentheses is also a number, 1 if it holds and 0 if not: `(load > 0)`. A number that depends on a condition is `(IF c THEN a ELSE b)`, always with its `ELSE` and in parentheses: `x.Pay * (IF x.Part = night THEN 2 ELSE 1)`, `(IF r.Day = 1 THEN 0 ELSE stock[Day = r.Day - 1].Left)`; for several cases, `ELSE IF c2 THEN ...`. `IF` is never a statement: a requirement that holds only sometimes is `MUSTBE ... WHENEVER ...`.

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
- In a lookup, a bare word after the test is a value (`Person = Wyn`), unless it is a loop variable.

## Idioms

Write each requirement's exact text in its `CONSTRAINT` line, and check that every condition in it (who, which shifts, how many) is in the block, and nothing from another requirement.

Name each row after what it stands for (`wyn`, `late`, `review`), not `r`: the name keeps the requirement's subject in view. Inside an aggregate, use a short name of its own (`x`), different from the names around it.

**One person, one shift.** Look the row up, and constrain it.
```
# Zed must work Monday morning.
MUSTBE rota[Person = Zed, Shift = MonAM].Works = 1
```

**A requirement on some rows.** Pick them in the lookup of a `FOREACH`, then constrain their chosen column. Keep every word of the requirement in the lookup: here, both the person and the day.
```
# Wyn can't work on Tuesday.
FOREACH wyn IN rota[Person = Wyn, Day = 2]
MUSTBE wyn.Works = 0
```

**"Only".** A person who only works some shifts doesn't work the others: pick the others, and set them to 0.
```
# Zed only works mornings.
FOREACH zed IN rota[Person = Zed, Part <> am]
MUSTBE zed.Works = 0
```

**How many, per group.** Loop over the groups' values with `DOMAIN`, and `COUNT` the rows of each group that are chosen.
```
# Every afternoon shift needs two people.
FOREACH s IN DOMAIN(rota[Part = pm].Shift)
MUSTBE COUNT(rota[Shift = s, Works = 1]) = 2

# Nobody works twice on the same day.
FOREACH p IN DOMAIN(rota.Person)
FOREACH d IN DOMAIN(rota.Day)
MUSTBE COUNT(rota[Person = p, Day = d, Works = 1]) <= 1
```

**Someone of a kind, per group.** The kind goes in the lookup.
```
# Every shift needs Vera or Zed.
FOREACH s IN DOMAIN(rota.Shift)
MUSTBE COUNT(rota[Shift = s, Person IN (Vera, Zed), Works = 1]) >= 1
```

**The same sentence for many things.** When the request repeats a sentence with other names and numbers ("Area 1 needs 2 of the sites A, B and C. Area 2 needs 1 of the sites B and D. ..."), those are data: give them a table of their own, with no `UNKNOWN` column, and write the requirement once, in a loop over its rows.
```
TABLE sites
    KNOWN   (Site, Cost) IN ((A, 4), (B, 2), (C, 3), (D, 5))
    UNKNOWN Open         IN 0..1

# One row per area: how many sites it needs, and which ones can serve it.
TABLE areas
    KNOWN (Area, Need, Sites) IN ((1, 2, (A, B, C)), (2, 1, (B, D)))

# Each area is served by as many of its sites as it needs.
FOREACH a IN areas
MUSTBE COUNT(sites[Site IN a.Sites, Open = 1]) >= a.Need
```
The same for a choice that each thing makes from a list of its own: `FOREACH p IN people`, `MUSTBE p.Car IN p.Likes`.

**At most one, or none.** A row always gets a value of its `UNKNOWN` column. When a thing may be left out ("at most one", "as many as possible", "may be rejected"), don't choose its partner: make a table with one row per pair that is allowed, and choose whether each pair happens.
```
# One row per guest and room they like.
TABLE stays
    KNOWN   (Guest, Room) IN ((Ann, 1), (Ann, 2), (Bob, 2), (Cy, 2))
    UNKNOWN Happens       IN 0..1

# A guest gets at most one room.
FOREACH g IN DOMAIN(stays.Guest)
MUSTBE COUNT(stays[Guest = g, Happens = 1]) <= 1

# A room takes at most one guest.
FOREACH r IN DOMAIN(stays.Room)
MUSTBE COUNT(stays[Room = r, Happens = 1]) <= 1

# As many guests as possible get a room.
MAXIMIZE COUNT(stays[Happens = 1])
```

**Different numbers for different groups.** Loop over the groups that share a number.
```
# Monday shifts need two people, the others one.
FOREACH s IN (MonAM, MonPM)
MUSTBE COUNT(rota[Shift = s, Works = 1]) >= 2

FOREACH s IN DOMAIN(rota.Shift)
MUSTBE COUNT(rota[Shift = s, Works = 1]) >= 1
```
(Two independent loops: two `CONSTRAINT` blocks with the same quoted text.)

**One group's total.** A single `COUNT` of a lookup (or a `SUM`, of hours or weights), a number to compare; `LOCAL` can name it.
```
# Monday morning needs more people than Monday afternoon.
MUSTBE COUNT(rota[Shift = MonAM, Works = 1]) > COUNT(rota[Shift = MonPM, Works = 1])

# Vera works at least once.
MUSTBE COUNT(rota[Person = Vera, Works = 1]) >= 1
```

**Only some rows.** Pick the others in the lookup, and say that none of them is chosen. For "every one", say that none is left out.
```
# Vera only works mornings.
MUSTBE COUNT(rota[Person = Vera, Part <> am, Works = 1]) = 0

# Zed works every Tuesday shift.
MUSTBE COUNT(rota[Person = Zed, Day = 2, Works = 0]) = 0
```

**Two rows together.** Put both in one lookup and count them; or loop over one, look the other up, and relate them.
```
# Vera and Wyn never work the same shift.
FOREACH s IN DOMAIN(rota.Shift)
MUSTBE COUNT(rota[Person IN (Vera, Wyn), Shift = s, Works = 1]) <= 1

# Vera and Wyn always work together.
FOREACH vera IN rota[Person = Vera]
MUSTBE vera.Works = rota[Person = Wyn, Shift = vera.Shift].Works
```

**Not both of two shifts.** Put the two shifts in one lookup, and allow at most one of them; "and then" between two named shifts adds nothing.
```
# Nobody works the Monday afternoon and then the Tuesday morning.
FOREACH p IN DOMAIN(rota.Person)
MUSTBE COUNT(rota[Person = p, Shift IN (MonPM, TueAM), Works = 1]) <= 1
```

**The next day, every day.** When the rule repeats for every day, give the table a numbered column, and look the next row up with `+ 1`. Leave out the rows that have no next one: a lookup used as one value needs exactly one row.
```
# Nobody works an afternoon and then the next morning.
FOREACH late IN rota[Part = pm, Day < 2]
MUSTBE rota[Person = late.Person, Day = late.Day + 1, Part = am].Works = 0 WHENEVER late.Works = 1
```

**Balance.** Spread the work as evenly as possible: minimize the largest total.
```
MINIMIZE MAX(COUNT(rota[Person = p, Works = 1]) FOR p IN DOMAIN(rota.Person))
```

**Order and dates, when the chosen column is a time.** With a table of tasks and a chosen `Day`:
```
# The draft is reviewed before it is printed, and printed on a different day from the layout.
MUSTBE tasks[Task = Review].Day < tasks[Task = Print].Day AND tasks[Task = Print].Day <> tasks[Task = Layout].Day

# At most two tasks a day.
FOREACH d IN DOMAIN(tasks.Day)
MUSTBE COUNT(tasks[Day = d]) <= 2

# Every task is on a different day.
MUSTBE ALLDIFFERENT(tasks.Day)
```

**Things put in places, by name.** One row per thing, and the place it goes in as a chosen name; a total per place looks the place up.
```
TABLE parcels
    KNOWN   (Parcel, Kg) IN ((Desk, 30), (Chair, 8), (Shelf, 20))
    UNKNOWN Truck        IN (Small, Big)

# A truck carries at most 40 kg.
FOREACH t IN DOMAIN(parcels.Truck)
MUSTBE SUM(parcels[Truck = t].Kg) <= 40

# The Desk goes in the Big truck.
MUSTBE parcels[Parcel = Desk].Truck = Big
```

**Only when a choice is made.** Write the requirement, then the condition on chosen values after `WHENEVER`. Use it only for a real condition: a `MUSTBE` without it holds always.
```
# Whenever Vera works a morning, she also works that afternoon.
FOREACH morning IN rota[Person = Vera, Part = am]
MUSTBE rota[Person = Vera, Day = morning.Day, Part = pm].Works = 1 WHENEVER morning.Works = 1

# A parcel on the Small truck weighs at most 25 kg.
FOREACH p IN parcels
MUSTBE p.Kg <= 25 WHENEVER p.Truck = Small
```

**How many groups meet a condition** ("as few trucks as possible": the trucks with any load). Count with a condition.
```
# Use as few trucks as possible.
MINIMIZE COUNT(SUM(parcels[Truck = t].Kg) > 0 FOR t IN DOMAIN(parcels.Truck))
```

**A cost only past a limit** (early or late, over or under). `MAX(0, ...)` is the amount past it, and 0 on the other side: no condition needed. Put each row's rates in its table.
```
TABLE tasks
    KNOWN   (Task, Due, EarlyCost, LateCost) IN ((Review, 3, 1, 5), (Print, 5, 2, 9))
    UNKNOWN Day IN 1..7

# Each day early costs EarlyCost, each day late LateCost.
MINIMIZE SUM(x.EarlyCost * MAX(0, x.Due - x.Day) + x.LateCost * MAX(0, x.Day - x.Due) FOR x IN tasks)
```
The distance either way, at one rate, is `ABS(x.Day - x.Due)`: `MINIMIZE SUM(ABS(x.Day - x.Due) FOR x IN tasks)`.

**Two kinds of thing, two tables.** When something is known or decided about a thing on its own (a truck's size, whether a site is open), give that thing a table of its own, and look its row up through the choice that points to it.
```
TABLE parcels
    KNOWN   (Parcel, Kg) IN ((Desk, 30), (Chair, 8), (Shelf, 20))
    UNKNOWN Truck        IN (Small, Big)

TABLE trucks
    KNOWN   (Truck, Size) IN ((Small, 25), (Big, 60))
    UNKNOWN Hired         IN 0..1

# A parcel only goes on a hired truck, and fits in it.
FOREACH p IN parcels
LOCAL truck = trucks[Truck = p.Truck]
MUSTBE truck.Hired = 1 AND p.Kg <= truck.Size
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
    HOLDS "the Yard is not a stop: the route goes from it to stop 1 and back from stop 3"

CONSTRAINT "Baker comes before Cook."
    MUSTBE stops[Shop = Baker].Stop < stops[Shop = Cook].Stop

OBJECTIVE "The shortest route."
    MINIMIZE legs[From = Yard, To = stops[Stop = 1].Shop].Km
           + SUM(legs[From = stops[Stop = i].Shop, To = stops[Stop = i + 1].Shop].Km FOR i IN 1..2)
           + legs[From = stops[Stop = 3].Shop, To = Yard].Km
```

**A value no table has.** When a piece needs a value that no table has (hiring as few trucks as possible needs how many trucks are hired), write it where it is needed, or name it with a `GLOBAL` when several blocks need it. A `GLOBAL` only names a value; what the request asks for goes in a `CONSTRAINT`.
```
# The trucks that carry a parcel.
GLOBAL hired = COUNT(COUNT(parcels[Truck = t]) > 0 FOR t IN DOMAIN(parcels.Truck))

OBJECTIVE "Hire as few trucks as possible."
    MINIMIZE hired
```

## Designing the table

- The tables reflect the text. The `ANSWER` table has one row for each thing the request asks to place or decide, as many as the request names: five shops, five rows (one per shop, or one per stop). What the request already fixes (a route that starts and ends at the depot) is not a row to choose: leave it out of the table, and its requirement `HOLDS`.
- One row for each combination of the things the request is about (a person and a shift; a task), and a chosen column for what is to be decided (whether the person works it; the task's day).
- Split names into the parts the requirements talk about, as given columns that go together: a shift `MonAM` becomes `(MonAM, 1, am)` e.g., in rows `(Shift, Day, Part)`, so that "mornings" is `Part = am` and "the next day" is `Day = r.Day + 1`.
- The table states what is possible before any requirement. Don't build a requirement into it: if the request says "we have four days", let the days go up to the number of tasks, and state the four days as that requirement's `CONSTRAINT`. Then, when the requirements can't all hold, the conflict can name it.
- A fact about one of the things (a person's role, a skill) goes with it, as known columns that go together: `KNOWN (Person, Role) IN ((Vera, lead), (Wyn, helper), (Zed, helper))`. A separate `KNOWN Role IN (lead, helper)` would give every person every role.
- A `GLOBAL` list is only for a group the request names that is not a column of a table, such as "the seniors" among the people. Don't list a table's own values again (the days, the parts of a day): the table already has them, and `DOMAIN(t.Col)` lists them; to name some of them, `GLOBAL weekend = DOMAIN(days[Kind = rest].Day)`.
  ```
  # 4. Every shift needs one of the seniors, Vera and Zed.
  GLOBAL seniors = (Vera, Zed)

  CONSTRAINT "Every shift needs one of the seniors, Vera and Zed."
      FOREACH s IN DOMAIN(rota.Shift)
      MUSTBE COUNT(rota[Shift = s, Person IN seniors, Works = 1]) >= 1
  ```
- Numbers that go with each thing (a task's hours, a parcel's weight, a price) go in the same tuple as its name, and are used as `r.Col`:
  ```
  TABLE jobs
      KNOWN   (Task, Hours) IN ((Paint, 3), (Sand, 2), (Varnish, 1))
      KNOWN   Day           IN 1..2
      UNKNOWN Does          IN 0..1

  # No more than 4 hours of work a day.
  FOREACH d IN DOMAIN(jobs.Day)
  MUSTBE SUM(x.Hours * x.Does FOR x IN jobs[Day = d]) <= 4
  ```
  Separate columns, `KNOWN Task IN (Paint, Sand, Varnish)` and `KNOWN Hours IN (3, 2, 1)`, would be a **cross product**: a row for every task with every number of hours, 9 rows instead of 3, and Paint would also take 1 hour.
- Number what has an order (days, weeks, slots), so that `+ 1` and `<` work on it.
- Keep the request's own names for things, spelled as it spells them (`MonAM`, `Review`), in one word: "Facility 1" is `Facility1`. Give derived values (`am`, `pm`) lowercase names.
