# MiniZinc and tablemate

MiniZinc and tablemate are two modeling languages for constraint and optimization problems: you write what is known, what has to be decided, what must hold and what the goal is, and a solver finds the best plan. Here is how the same thing is written in the two languages. A model is written in one of them only: they are never mixed.

## The same problem in both

> Three people (Vera, Wyn, Zed) staff a ticket kiosk on Monday and Tuesday, mornings and afternoons.
> 1. Every shift needs someone.
> 2. Wyn can't work on Tuesday.
> 3. Nobody works more than 2 shifts.
>
> Goal: as few shifts as possible for Vera.

```minizinc
enum PERSON = {Vera, Wyn, Zed};
enum SHIFT = {MonAM, MonPM, TueAM, TuePM};
enum PART = {am, pm};
array[SHIFT] of int: day = [1, 1, 2, 2];
array[SHIFT] of PART: part = [am, pm, am, pm];

% 1 if the person works the shift, 0 if not
array[PERSON, SHIFT] of var 0..1: works;

% Every shift needs someone.
constraint forall(s in SHIFT)(sum(p in PERSON)(works[p, s]) >= 1);

% Wyn can't work on Tuesday.
constraint forall(s in SHIFT where day[s] = 2)(works[Wyn, s] = 0);

% Nobody works more than 2 shifts.
constraint forall(p in PERSON)(sum(s in SHIFT)(works[p, s]) <= 2);

% As few shifts as possible for Vera.
solve minimize sum(s in SHIFT)(works[Vera, s]);
```

```tablemate
# One row for each person and shift. Works: 1 if the person works the shift, 0 if not.
TABLE rota
    KNOWN   Person             IN (Vera, Wyn, Zed)
    KNOWN   (Shift, Day, Part) IN ((MonAM, 1, am), (MonPM, 1, pm), (TueAM, 2, am), (TuePM, 2, pm))
    UNKNOWN Works              IN 0..1

ANSWER rota

CONSTRAINT "Every shift needs someone."
    FOREACH s IN DOMAIN(rota.Shift)
    MUSTBE COUNT(rota[Shift = s, Works = 1]) >= 1

CONSTRAINT "Wyn can't work on Tuesday."
    FOREACH r IN rota[Person = Wyn, Day = 2]
    MUSTBE r.Works = 0

CONSTRAINT "Nobody works more than 2 shifts."
    FOREACH p IN DOMAIN(rota.Person)
    MUSTBE COUNT(rota[Person = p, Works = 1]) <= 2

OBJECTIVE "As few shifts as possible for Vera."
    MINIMIZE COUNT(rota[Person = Vera, Works = 1])
```

What differs:

| | MiniZinc | tablemate |
|---|---|---|
| data | arrays, with one value for each element of the index set, by position | `KNOWN` columns of a table; values that go together are in one tuple, `(MonAM, 1, am)`; nothing goes by position |
| what is decided | arrays of `var` | `UNKNOWN` columns: the solver chooses the value in each row |
| all the combinations | an array with two indexes, `[PERSON, SHIFT]` | two `KNOWN` lines: every value of one with every value of the other |
| one value | `works[Vera, MonAM]`, by its indexes | `rota[Person = Vera, Shift = MonAM].Works`, by the values of named columns |
| a requirement | `constraint ...;`, with its text in a comment | `CONSTRAINT "its text"`, then `FOREACH` lines, then `MUSTBE` |
| for each | `forall(s in SHIFT)(...)` | `FOREACH s IN DOMAIN(rota.Shift)`, for the values of a column, or `FOREACH r IN rota[...]`, for the rows; it holds for the lines after it, to the end of the block |
| the goal | `solve minimize e;`, `solve maximize e;`; without one, `solve satisfy;` | `OBJECTIVE "its text"` and `MINIMIZE e` or `MAXIMIZE e`; without one, nothing |
| the order | `include`, sets, data, variables, constraints, `solve` | `GLOBAL`s, `TABLE`s, `ANSWER` (the table with the plan), `CONSTRAINT`s, `OBJECTIVE` |
| form | every item ends with `;`; comments start with `%` | nothing ends a line; keywords are in capitals; comments start with `#` |

## Before writing: what is decided?

This is the hard part, and it is the same in both languages. Complete the sentence "a plan says, for each ..., ...".

| a plan says | MiniZinc | tablemate |
|---|---|---|
| for each thing, the one place, day or amount it gets | `array[PARCEL] of var TRUCK: truck;` | a row per thing: `KNOWN (Parcel, Kg) IN ((Desk, 30), (Chair, 8))`, `UNKNOWN Truck IN (Small, Big)` |
| for each pair, whether it happens, or how much | `array[PERSON, SHIFT] of var 0..1: works;` | a row per pair: `KNOWN Person IN (...)`, `KNOWN Shift IN (...)`, `UNKNOWN Works IN 0..1` |
| for each position, what comes there | `array[1..3] of var SHOP: stop;` | a row per position: `KNOWN Stop IN 1..3`, `UNKNOWN Shop IN (...)` |
| for each period, how much is made and is left | `array[MONTH] of var 0..60: made;` and another for `left` | a row per period: `KNOWN Month IN 1..3`, `UNKNOWN Made IN 0..60`, `UNKNOWN Left IN 0..40` |
| a few numbers of different kinds | `var 0..40: tables;` | one row, with no `KNOWN`: `TABLE plan`, `UNKNOWN Tables IN 0..40`, used as `plan.Tables` |

- Decide each thing once. A thing always gets a value: when it may get none, decide for each pair whether it happens.
- Everything else is calculated from what is decided: a total, whether a truck is used, how many people are missing. Write the expression where it is needed, even when the request calls it a variable. A variable that no constraint ties to the rest is free: the solver gives it whatever makes the goal best.
- Write a constraint for every requirement that some choice of values could break, and for what the request takes for granted: every job gets somebody, two talks in one room don't overlap.
- Then look for the cheapest plan that breaks no constraint. If doing nothing passes, a constraint is missing. If two requirements can't both hold (the demand must be met, and a missing person costs 100), the one with a price is part of the goal.

## Yes or no for each pair

These add to the kiosk.

**One of them, some of them, "only".** "Only mornings" means that the others are 0.

```minizinc
% Zed must work Monday morning.
constraint works[Zed, MonAM] = 1;

% Vera only works mornings.
constraint forall(s in SHIFT where part[s] != am)(works[Vera, s] = 0);
```

```tablemate
CONSTRAINT "Zed must work Monday morning."
    MUSTBE rota[Person = Zed, Shift = MonAM].Works = 1

CONSTRAINT "Vera only works mornings."
    FOREACH r IN rota[Person = Vera, Part <> am]
    MUSTBE r.Works = 0
```

**How many, for each group.** Several loops, a kind of shift, a group of people.

```minizinc
% Every afternoon shift needs two people.
constraint forall(s in SHIFT where part[s] = pm)(sum(p in PERSON)(works[p, s]) = 2);

% Nobody works twice on the same day.
constraint forall(p in PERSON, d in 1..2)(sum(s in SHIFT where day[s] = d)(works[p, s]) <= 1);

% Every shift needs a senior: Vera or Zed.
set of PERSON: seniors = {Vera, Zed};
constraint forall(s in SHIFT)(sum(p in seniors)(works[p, s]) >= 1);
```

```tablemate
GLOBAL seniors = (Vera, Zed)

CONSTRAINT "Every afternoon shift needs two people."
    FOREACH s IN DOMAIN(rota[Part = pm].Shift)
    MUSTBE COUNT(rota[Shift = s, Works = 1]) = 2

CONSTRAINT "Nobody works twice on the same day."
    FOREACH p IN DOMAIN(rota.Person)
    FOREACH d IN DOMAIN(rota.Day)
    MUSTBE COUNT(rota[Person = p, Day = d, Works = 1]) <= 1

CONSTRAINT "Every shift needs a senior: Vera or Zed."
    FOREACH s IN DOMAIN(rota.Shift)
    MUSTBE COUNT(rota[Shift = s, Person IN seniors, Works = 1]) >= 1
```

**Two people.** Never together, always together.

```minizinc
% Vera and Wyn never work the same shift.
constraint forall(s in SHIFT)(works[Vera, s] + works[Wyn, s] <= 1);
```

```tablemate
CONSTRAINT "Vera and Wyn never work the same shift."
    FOREACH v IN rota[Person = Vera]
    MUSTBE v.Works + rota[Person = Wyn, Shift = v.Shift].Works <= 1
```

```minizinc
% Vera and Wyn always work together.
constraint forall(s in SHIFT)(works[Vera, s] = works[Wyn, s]);
```

```tablemate
CONSTRAINT "Vera and Wyn always work together."
    FOREACH v IN rota[Person = Vera]
    MUSTBE v.Works = rota[Person = Wyn, Shift = v.Shift].Works
```

**The next day.** The last day has no next one: leave it out.

```minizinc
% Nobody works an afternoon and then the next morning.
constraint forall(p in PERSON, s, t in SHIFT where part[s] = pm /\ part[t] = am /\ day[t] = day[s] + 1)(
    works[p, s] + works[p, t] <= 1);
```

```tablemate
CONSTRAINT "Nobody works an afternoon and then the next morning."
    FOREACH r IN rota[Part = pm, Day < 2]
    MUSTBE r.Works + rota[Person = r.Person, Day = r.Day + 1, Part = am].Works <= 1
```

**Only if.** A requirement that holds when something is chosen.

```minizinc
% If Zed works Monday morning, Wyn doesn't work that day.
constraint forall(s in SHIFT where day[s] = 1)(works[Zed, MonAM] = 1 -> works[Wyn, s] = 0);
```

```tablemate
CONSTRAINT "If Zed works Monday morning, Wyn doesn't work that day."
    FOREACH r IN rota[Person = Wyn, Day = 1]
    MUSTBE r.Works = 0 WHENEVER rota[Person = Zed, Shift = MonAM].Works = 1
```

**A shortage that costs.** When what is missing has a price, falling short is allowed: it is in the goal, and is no constraint.

```minizinc
array[SHIFT] of int: need = [2, 1, 1, 2];

% The lowest cost: each person missing from a shift costs 50, each shift worked 8.
solve minimize sum(s in SHIFT)(50 * max(0, need[s] - sum(p in PERSON)(works[p, s])))
             + 8 * sum(p in PERSON, s in SHIFT)(works[p, s]);
```

```tablemate
TABLE needs
    KNOWN (Shift, Need) IN ((MonAM, 2), (MonPM, 1), (TueAM, 1), (TuePM, 2))

OBJECTIVE "The lowest cost: each person missing from a shift costs 50, each shift worked 8."
    MINIMIZE SUM(50 * MAX(0, n.Need - COUNT(rota[Shift = n.Shift, Works = 1])) FOR n IN needs)
           + 8 * COUNT(rota[Works = 1])
```

**Balance.** Make the largest total as small as possible.

```minizinc
% Every shift needs two people.
constraint forall(s in SHIFT)(sum(p in PERSON)(works[p, s]) = 2);

% The work is spread as evenly as possible.
solve minimize max(p in PERSON)(sum(s in SHIFT)(works[p, s]));
```

```tablemate
CONSTRAINT "Every shift needs two people."
    FOREACH s IN DOMAIN(rota.Shift)
    MUSTBE COUNT(rota[Shift = s, Works = 1]) = 2

OBJECTIVE "The work is spread as evenly as possible."
    MINIMIZE MAX(COUNT(rota[Person = p, Works = 1]) FOR p IN DOMAIN(rota.Person))
```

**Only some pairs are allowed, and a thing may get none.** "At most one" is `<= 1`; if each must get one, `= 1`.

```minizinc
enum GUEST = {Ann, Bob, Cy};
set of int: ROOM = 1..2;
array[GUEST] of set of ROOM: likes = [{1, 2}, {2}, {2}];
array[GUEST, ROOM] of var 0..1: stays;

% A guest only gets a room they like.
constraint forall(g in GUEST, r in ROOM where not (r in likes[g]))(stays[g, r] = 0);

% A guest gets at most one room.
constraint forall(g in GUEST)(sum(r in ROOM)(stays[g, r]) <= 1);

% A room takes at most one guest.
constraint forall(r in ROOM)(sum(g in GUEST)(stays[g, r]) <= 1);

% As many guests as possible get a room.
solve maximize sum(g in GUEST, r in ROOM)(stays[g, r]);
```

```tablemate
# One row for each guest and room they like: the other pairs don't exist.
TABLE stays
    KNOWN   (Guest, Room) IN ((Ann, 1), (Ann, 2), (Bob, 2), (Cy, 2))
    UNKNOWN Happens       IN 0..1

ANSWER stays

CONSTRAINT "A guest only gets a room they like."
    # the table has no other rows

CONSTRAINT "A guest gets at most one room."
    FOREACH g IN DOMAIN(stays.Guest)
    MUSTBE COUNT(stays[Guest = g, Happens = 1]) <= 1

CONSTRAINT "A room takes at most one guest."
    FOREACH r IN DOMAIN(stays.Room)
    MUSTBE COUNT(stays[Room = r, Happens = 1]) <= 1

OBJECTIVE "As many guests as possible get a room."
    MAXIMIZE COUNT(stays[Happens = 1])
```

## One place for each thing

**Totals for each place, a cost for each thing and place, and a cost for each place that is used.** Whether a place is used is calculated from the choices.

```minizinc
enum PARCEL = {Desk, Chair, Shelf};
array[PARCEL] of int: kg = [30, 8, 20];
enum TRUCK = {Small, Big};
array[TRUCK] of int: size = [25, 60];
array[TRUCK] of int: fee = [40, 70];
array[PARCEL, TRUCK] of int: cost = [| 9, 6 | 3, 4 | 5, 5 |];

array[PARCEL] of var TRUCK: truck;

% A truck carries at most its size.
constraint forall(t in TRUCK)(sum(p in PARCEL)(kg[p] * (truck[p] = t)) <= size[t]);

% The Desk goes in the Big truck.
constraint truck[Desk] = Big;

% The Desk and the Chair go in different trucks.
constraint truck[Desk] != truck[Chair];

% The lowest cost: each parcel's cost in its truck, and the fee of each truck that carries a parcel.
solve minimize sum(p in PARCEL)(cost[p, truck[p]])
             + sum(t in TRUCK)(fee[t] * (exists(p in PARCEL)(truck[p] = t)));
```

```tablemate
TABLE parcels
    KNOWN   (Parcel, Kg) IN ((Desk, 30), (Chair, 8), (Shelf, 20))
    UNKNOWN Truck        IN (Small, Big)

TABLE trucks
    KNOWN (Truck, Size, Fee) IN ((Small, 25, 40), (Big, 60, 70))

# A matrix: one row in parentheses for each parcel, with one value for each truck.
TABLE costs
    KNOWN (Parcel IN (Desk, Chair, Shelf), Truck IN (Small, Big), Cost) IN ((9, 6), (3, 4), (5, 5))

ANSWER parcels

CONSTRAINT "A truck carries at most its size."
    FOREACH t IN trucks
    MUSTBE SUM(parcels[Truck = t.Truck].Kg) <= t.Size

CONSTRAINT "The Desk goes in the Big truck."
    MUSTBE parcels[Parcel = Desk].Truck = Big

CONSTRAINT "The Desk and the Chair go in different trucks."
    MUSTBE parcels[Parcel = Desk].Truck <> parcels[Parcel = Chair].Truck

OBJECTIVE "The lowest cost: each parcel's cost in its truck, and the fee of each truck that carries a parcel."
    MINIMIZE SUM(costs[Parcel = p.Parcel, Truck = p.Truck].Cost FOR p IN parcels)
           + SUM(t.Fee * (COUNT(parcels[Truck = t.Truck]) > 0) FOR t IN trucks)
```

**How many places are used**, as the goal.

```minizinc
% As few trucks as possible.
solve minimize sum(t in TRUCK)(exists(p in PARCEL)(truck[p] = t));
```

```tablemate
OBJECTIVE "As few trucks as possible."
    MINIMIZE COUNT(COUNT(parcels[Truck = t.Truck]) > 0 FOR t IN trucks)
```

**A list for each thing.** "Area 1 needs 2 of the sites A, B and C. Area 2 needs 1 of the sites B and D." is data, and one requirement in a loop.

```minizinc
enum SITE = {A, B, C, D};
array[SITE] of int: cost = [4, 2, 3, 5];
set of int: AREA = 1..2;
array[AREA] of int: need = [2, 1];
array[AREA] of set of SITE: serves = [{A, B, C}, {B, D}];

array[SITE] of var 0..1: open;

% Each area is served by as many of its sites as it needs.
constraint forall(a in AREA)(sum(s in serves[a])(open[s]) >= need[a]);

% The lowest cost of the open sites.
solve minimize sum(s in SITE)(cost[s] * open[s]);
```

```tablemate
TABLE sites
    KNOWN   (Site, Cost) IN ((A, 4), (B, 2), (C, 3), (D, 5))
    UNKNOWN Open         IN 0..1

TABLE areas
    KNOWN (Area, Need, Sites) IN ((1, 2, (A, B, C)), (2, 1, (B, D)))

ANSWER sites

CONSTRAINT "Each area is served by as many of its sites as it needs."
    FOREACH a IN areas
    MUSTBE COUNT(sites[Site IN a.Sites, Open = 1]) >= a.Need

OBJECTIVE "The lowest cost of the open sites."
    MINIMIZE SUM(x.Cost * x.Open FOR x IN sites)
```

The other way round, the things whose list holds a value:

```minizinc
enum TOPIC = {law, tax, audit};
enum COURSE = {Basics, Plus, Full};
array[COURSE] of int: price = [30, 40, 80];
array[COURSE] of set of TOPIC: topics = [{law, tax}, {tax, audit}, {law, tax, audit}];

array[COURSE] of var 0..1: taken;

% Every topic is in at least one course that is taken.
constraint forall(t in TOPIC)(sum(c in COURSE where t in topics[c])(taken[c]) >= 1);

% The lowest price.
solve minimize sum(c in COURSE)(price[c] * taken[c]);
```

```tablemate
TABLE courses
    KNOWN   (Course, Price, Topics) IN ((Basics, 30, (law, tax)), (Plus, 40, (tax, audit)), (Full, 80, (law, tax, audit)))
    UNKNOWN Taken                   IN 0..1

ANSWER courses

CONSTRAINT "Every topic is in at least one course that is taken."
    FOREACH t IN DOMAIN(courses.Topics)
    MUSTBE COUNT(t IN x.Topics AND x.Taken = 1 FOR x IN courses) >= 1

OBJECTIVE "The lowest price."
    MINIMIZE SUM(x.Price * x.Taken FOR x IN courses)
```

## Amounts

**How much of each product**, with what each one uses of each machine.

```minizinc
enum PRODUCT = {Lamp, Vase};
array[PRODUCT] of int: profit = [30, 20];
enum MACHINE = {Saw, Kiln};
array[MACHINE] of int: hours = [40, 60];
array[PRODUCT, MACHINE] of int: uses = [| 2, 1 | 1, 3 |];

array[PRODUCT] of var 0..40: made;

% A machine works at most its hours.
constraint forall(m in MACHINE)(sum(p in PRODUCT)(uses[p, m] * made[p]) <= hours[m]);

% At least twice as many lamps as vases.
constraint made[Lamp] >= 2 * made[Vase];

% The highest profit.
solve maximize sum(p in PRODUCT)(profit[p] * made[p]);
```

```tablemate
TABLE products
    KNOWN   (Product, Profit) IN ((Lamp, 30), (Vase, 20))
    UNKNOWN Made              IN 0..40

TABLE machines
    KNOWN (Machine, Hours) IN ((Saw, 40), (Kiln, 60))

TABLE uses
    KNOWN (Product IN (Lamp, Vase), Machine IN (Saw, Kiln), Hours) IN ((2, 1), (1, 3))

ANSWER products

CONSTRAINT "A machine works at most its hours."
    FOREACH m IN machines
    MUSTBE SUM(uses[Product = p.Product, Machine = m.Machine].Hours * p.Made FOR p IN products) <= m.Hours

CONSTRAINT "At least twice as many lamps as vases."
    MUSTBE products[Product = Lamp].Made >= 2 * products[Product = Vase].Made

OBJECTIVE "The highest profit."
    MAXIMIZE SUM(p.Profit * p.Made FOR p IN products)
```

**How much from each place to each other one.**

```minizinc
enum FARM = {North, South};
array[FARM] of int: stock = [50, 40];
enum SHOP = {Inn, Cafe};
array[SHOP] of int: need = [30, 45];
array[FARM, SHOP] of int: cost = [| 2, 5 | 4, 3 |];

array[FARM, SHOP] of var 0..50: sent;

% A farm sends at most its stock.
constraint forall(f in FARM)(sum(s in SHOP)(sent[f, s]) <= stock[f]);

% A shop receives what it needs.
constraint forall(s in SHOP)(sum(f in FARM)(sent[f, s]) = need[s]);

% The lowest cost.
solve minimize sum(f in FARM, s in SHOP)(cost[f, s] * sent[f, s]);
```

```tablemate
TABLE farms
    KNOWN (Farm, Stock) IN ((North, 50), (South, 40))

TABLE shops
    KNOWN (Shop, Need) IN ((Inn, 30), (Cafe, 45))

TABLE roads
    KNOWN   (Farm IN (North, South), Shop IN (Inn, Cafe), Cost) IN ((2, 5), (4, 3))
    UNKNOWN Sent IN 0..50

ANSWER roads

CONSTRAINT "A farm sends at most its stock."
    FOREACH f IN farms
    MUSTBE SUM(roads[Farm = f.Farm].Sent) <= f.Stock

CONSTRAINT "A shop receives what it needs."
    FOREACH s IN shops
    MUSTBE SUM(roads[Shop = s.Shop].Sent) = s.Need

OBJECTIVE "The lowest cost."
    MINIMIZE SUM(x.Cost * x.Sent FOR x IN roads)
```

**What is left from one period to the next.** Each period is tied to the one before, and the first to the start.

```minizinc
set of int: MONTH = 1..3;
array[MONTH] of int: need = [30, 50, 20];
array[MONTH] of int: price = [5, 7, 9];

array[MONTH] of var 0..60: made;
array[MONTH] of var 0..40: left;

% The need of each month is met; 10 are there at the start.
constraint forall(m in MONTH)(left[m] = (if m = 1 then 10 else left[m - 1] endif) + made[m] - need[m]);

% Nothing is left at the end.
constraint left[3] = 0;

% The lowest cost: each piece costs its month's price, and 2 for each month it is kept.
solve minimize sum(m in MONTH)(price[m] * made[m] + 2 * left[m]);
```

```tablemate
TABLE months
    KNOWN   (Month, Need, Price) IN ((1, 30, 5), (2, 50, 7), (3, 20, 9))
    UNKNOWN Made                 IN 0..60
    UNKNOWN Left                 IN 0..40

ANSWER months

CONSTRAINT "The need of each month is met; 10 are there at the start."
    FOREACH m IN months
    MUSTBE m.Left = (IF m.Month = 1 THEN 10 ELSE months[Month = m.Month - 1].Left) + m.Made - m.Need

CONSTRAINT "Nothing is left at the end."
    MUSTBE months[Month = 3].Left = 0

OBJECTIVE "The lowest cost: each piece costs its month's price, and 2 for each month it is kept."
    MINIMIZE SUM(x.Price * x.Made + 2 * x.Left FOR x IN months)
```

## Times and order

**A day for each task, and a cost only past a limit.** `max(0, ...)` is the amount past the limit, and 0 on the other side.

```minizinc
enum TASK = {Review, Print, Layout, Pack};
array[TASK] of int: due = [3, 5, 5, 5];
array[TASK] of int: early_cost = [1, 2, 1, 3];
array[TASK] of int: late_cost = [5, 9, 4, 8];

array[TASK] of var 1..7: day;

% The Review is at least 2 days before the Print.
constraint day[Review] + 2 <= day[Print];

% At most two tasks a day.
constraint forall(d in 1..7)(sum(t in TASK)(day[t] = d) <= 2);

% The lowest cost of being early or late.
solve minimize sum(t in TASK)(early_cost[t] * max(0, due[t] - day[t]) + late_cost[t] * max(0, day[t] - due[t]));
```

```tablemate
TABLE tasks
    KNOWN   (Task, Due, EarlyCost, LateCost) IN ((Review, 3, 1, 5), (Print, 5, 2, 9), (Layout, 5, 1, 4), (Pack, 5, 3, 8))
    UNKNOWN Day                              IN 1..7

ANSWER tasks

CONSTRAINT "The Review is at least 2 days before the Print."
    MUSTBE tasks[Task = Review].Day + 2 <= tasks[Task = Print].Day

CONSTRAINT "At most two tasks a day."
    FOREACH d IN DOMAIN(tasks.Day)
    MUSTBE COUNT(tasks[Day = d]) <= 2

OBJECTIVE "The lowest cost of being early or late."
    MINIMIZE SUM(x.EarlyCost * MAX(0, x.Due - x.Day) + x.LateCost * MAX(0, x.Day - x.Due) FOR x IN tasks)
```

**All different, and the end as early as possible.**

```minizinc
include "globals.mzn";

% Every task is on a different day.
constraint all_different([day[t] | t in TASK]);

% Everything is finished as early as possible.
solve minimize max(t in TASK)(day[t]);
```

```tablemate
CONSTRAINT "Every task is on a different day."
    MUSTBE ALLDIFFERENT(tasks.Day)

OBJECTIVE "Everything is finished as early as possible."
    MINIMIZE MAX(tasks.Day)
```

**One at a time, in an order to choose.** Of two things that share a room or a machine, one ends before the other starts: both orders, joined by "or".

```minizinc
enum TALK = {Opening, Demo, Panel};
array[TALK] of int: minutes = [40, 20, 30];

array[TALK] of var 0..120: start;

% The talks share one room.
constraint forall(a, b in TALK where a < b)(
    start[a] + minutes[a] <= start[b] \/ start[b] + minutes[b] <= start[a]);

% End as early as possible.
solve minimize max(t in TALK)(start[t] + minutes[t]);
```

```tablemate
TABLE talks
    KNOWN   (Talk, Minutes) IN ((Opening, 40), (Demo, 20), (Panel, 30))
    UNKNOWN Start           IN 0..120

ANSWER talks

CONSTRAINT "The talks share one room."
    FOREACH a IN talks
    FOREACH b IN talks[Talk <> a.Talk]
    MUSTBE a.Start + a.Minutes <= b.Start OR b.Start + b.Minutes <= a.Start

OBJECTIVE "End as early as possible."
    MINIMIZE MAX(x.Start + x.Minutes FOR x IN talks)
```

**Values in increasing order.** Number the places, and compare each with the next.

```minizinc
% Child, Student, Adult, Premium
array[1..4] of var 5..40: price;

% Each ticket costs at least 3 more than the one before.
constraint forall(i in 1..3)(price[i + 1] >= price[i] + 3);

% The lowest total.
solve minimize sum(price);
```

```tablemate
TABLE tickets
    KNOWN   (Ticket, Place) IN ((Child, 1), (Student, 2), (Adult, 3), (Premium, 4))
    UNKNOWN Price           IN 5..40

ANSWER tickets

CONSTRAINT "Each ticket costs at least 3 more than the one before."
    FOREACH t IN tickets
    FOREACH next IN tickets[Place = t.Place + 1]
    MUSTBE next.Price >= t.Price + 3

OBJECTIVE "The lowest total."
    MINIMIZE SUM(tickets.Price)
```

**A route.** The place at each stop is chosen; the length adds up the legs between consecutive stops.

```minizinc
include "globals.mzn";
enum PLACE = {Yard, Baker, Smith, Cook};
array[PLACE, PLACE] of int: km = [| 0, 5, 1, 3
                                  | 5, 0, 2, 4
                                  | 1, 2, 0, 3
                                  | 3, 4, 3, 0 |];

array[1..3] of var {Baker, Smith, Cook}: stop;

% The van visits each shop once.
constraint all_different(stop);

% Baker comes before Cook.
constraint forall(i, j in 1..3 where i < j)(not (stop[i] = Cook /\ stop[j] = Baker));

% The shortest route from the Yard and back to it.
solve minimize km[Yard, stop[1]] + sum(i in 1..2)(km[stop[i], stop[i + 1]]) + km[stop[3], Yard];
```

```tablemate
TABLE stops
    KNOWN   Stop IN 1..3
    UNKNOWN Shop IN (Baker, Smith, Cook)

TABLE legs
    KNOWN (From IN (Yard, Baker, Smith, Cook), To IN (Yard, Baker, Smith, Cook), Km) IN (
        (0, 5, 1, 3),
        (5, 0, 2, 4),
        (1, 2, 0, 3),
        (3, 4, 3, 0))

ANSWER stops

CONSTRAINT "The van visits each shop once."
    MUSTBE ALLDIFFERENT(stops.Shop)

CONSTRAINT "Baker comes before Cook."
    MUSTBE stops[Shop = Baker].Stop < stops[Shop = Cook].Stop

OBJECTIVE "The shortest route from the Yard and back to it."
    MINIMIZE legs[From = Yard, To = stops[Stop = 1].Shop].Km
           + SUM(legs[From = stops[Stop = i].Shop, To = stops[Stop = i + 1].Shop].Km FOR i IN 1..2)
           + legs[From = stops[Stop = 3].Shop, To = Yard].Km
```

## Word for word

| | MiniZinc | tablemate |
|---|---|---|
| comparisons | `= != < <= > >=` | `= <> < <= > >=` |
| and, or, not | `/\`, `\/`, `not` | `AND`, `OR`, `NOT` |
| b, if a | `a -> b` | `MUSTBE b WHENEVER a` |
| one value or the other | `if c then a else b endif` | `(IF c THEN a ELSE b)`, always in parentheses |
| in a list, in a range | `x in {2, 4}`, `x in 1..3` | `x IN (2, 4)`, `x IN 1..3` |
| not in | `not (x in {2, 4})` | `x NOT IN (2, 4)` |
| remainder, absolute value | `n mod 2`, `abs(e)` | `n % 2`, `ABS(e)` |
| the largest of a few | `max(a, b)`, `max([a, b, c])` | `MAX(a, b)`, `MAX(a, b, c)` |
| a sum over things | `sum(p in PARCEL)(kg[p] * taken[p])` | `SUM(x.Kg * x.Taken FOR x IN parcels)` |
| a sum of some of them | `sum(p in PARCEL where kg[p] > 9)(taken[p])` | `SUM(parcels[Kg > 9].Taken)` |
| how many meet a condition | `sum(p in PARCEL)(truck[p] = Big)` | `COUNT(parcels[Truck = Big])` |
| over pairs | `sum(a, b in TASK where a < b)(...)` | `SUM(... FOR a IN tasks FOR b IN tasks[Place > a.Place])`, with a numbered column |
| a condition as 0 or 1 | `(load > 0)`, `bool2int(load > 0)` | `(load > 0)` |
| a number with a name | `int: cap = 35;` | `GLOBAL cap = 35` |
| a list with a name | `set of PERSON: seniors = {Vera, Zed};` | `GLOBAL seniors = (Vera, Zed)` |
| an expression with a name | `var int: total = sum(...);` | `GLOBAL total = SUM(...)`; inside a block, `LOCAL load = SUM(...)`, and `LOCAL r = rota[...]` for one row |

## Common mistakes

In MiniZinc:

| wrong | right |
|---|---|
| `sum(p in PERSON) works[p, s] >= 1` | `sum(p in PERSON)(works[p, s]) >= 1`: the expression of a loop goes in parentheses |
| `works[p][s]` | `works[p, s]` |
| `array[1..2, 1..2] of int: m = [[1, 2], [3, 4]];` | `m = [\| 1, 2 \| 3, 4 \|]` |
| `array[0..2] of int: due = [5, 7, 4];` | `due = array1d(0..2, [5, 7, 4])`: a list counts from 1; or number the things from 1 |
| `if x > 3 then y = 1` | `x > 3 -> y = 1` |
| `max(x, y, 3)` | `max([x, y, 3])` |
| `enum DAY = {Mon, Tue};` and then `d + 1` | `set of int: DAY = 1..2;`: only numbers have a next one |
| `var int: x;` | `var 0..100: x;`: every variable needs its bounds |
| the same name for an enum's value and for something else | a name is used once in the whole model |

In tablemate:

| wrong | right |
|---|---|
| `KNOWN Task IN (Paint, Sand)` and `KNOWN Hours IN (3, 2)` | `KNOWN (Task, Hours) IN ((Paint, 3), (Sand, 2))`: two lines give every combination, and Paint would take 3 hours and also 2 |
| `rota[p, s]`, `hours[2]` | `rota[Person = p, Shift = s]`, `jobs[Task = Sand].Hours`: a row is found by its values |
| `COUNT(rota[Shift = s])` for the people who work | `COUNT(rota[Shift = s, Works = 1])`: without `Works = 1` it counts all the rows |
| `FOREACH r IN rota[Works = 1]` | `FOREACH r IN rota` and `MUSTBE ... WHENEVER r.Works = 1`: a `FOREACH` can't pick rows by what the solver chooses; `COUNT`, `SUM`, `MAX` and `MIN` can |
| `parcels.Kg <= 30`, for each parcel | `FOREACH p IN parcels`, `MUSTBE p.Kg <= 30` |
| `a -> b`, `IF a THEN MUSTBE b` | `MUSTBE b WHENEVER a` |
| `FOR x IN jobs WHERE x.Day = 1` | `FOR x IN jobs[Day = 1]` |
| `areas[Sites = A]` | a list goes after `IN`: `COUNT(A IN x.Sites FOR x IN areas)` |

## Names and numbers

- Keep the request's own names, in one word: "Facility 1" is `Facility1`. Names have letters, digits and `_`, and start with a letter.
- Number what has an order (days, weeks, slots), so that `+ 1` and `<` work on it.
- Copy the request's numbers, and write the formula: don't calculate by hand. Write all the data in the model: there is no data file.
- The bounds of a variable are what is possible, wide enough for every plan; the request's own limits are constraints.
- tablemate has whole numbers only: multiply both sides, `2 * A - B <= 80` for "half of A minus a quarter of B is at most 20". MiniZinc also has `float` and `var 0.0..10.0: y;`.
