# The MiniZinc language

A MiniZinc model states a problem as **parameters**, facts fixed in advance; **decision variables**, declared with `var`, whose values the solver must determine; **constraints**, which must all hold; and one **solve** item, with the goal if there is one.

## A first example

> Three people (Vera, Wyn, Zed) staff a ticket kiosk on Monday and Tuesday, mornings and afternoons.
> 1. Every shift needs someone.
> 2. Wyn can't work on Tuesday.
> 3. Nobody works more than 2 shifts.
>
> Goal: as few shifts as possible for Vera.

```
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

The array `works` has one variable for each person and shift: 12 variables. Each stands for a **possibility** ("Vera works MonAM"), and the solver decides whether it happens. The facts about a shift, its day and its part, are arrays indexed by the shift.

## From the request to the model

Choosing the variables right is the hard part: the constraints follow from them. Go through these steps, in this order, before writing.

**1. What does the plan say?** Complete the sentence "a plan says, for each ..., ...". The "for each" is the index set of an array, what is decided is its `var`.

| a plan says | the variables |
|---|---|
| for each thing, the one place, day or amount it gets | one per thing: `array[PARCEL] of var TRUCK: truck`, or `array[TASK] of var 1..7: day`, or `array[PRODUCT] of var 0..60: amount` |
| for each pair, whether it happens (a person works several shifts, a guest may get no room) | one per pair: `array[PERSON, SHIFT] of var 0..1: works` |
| for each position, what comes there (a route, a queue) | one per position: `array[0..4] of var PLACE: stop` |
| for each named number to find ("a < b < c"), its value | one per name, in order: `enum NAME = {A, B, C};`, `array[NAME] of var {2, 5, 9}: value`; not one per value, that chooses a name |
| for each period, how much is made and how much is left | two per period: `array[MONTH] of var 0..60: made`, `array[MONTH] of var 0..40: left` |
| a few numbers of different kinds, each with limits of its own | `var 0..40: tables`, `var -10..30: heat` |

Decide each thing **once**. If each task has a variable for its day, there is no second array where each day has a variable for its task. A variable always gets a value: when a thing may get none, use one 0..1 variable per pair.

**2. What is known?** Each fact is an array indexed by the thing it is about: `array[PARCEL] of int: kg = [30, 8]`. A fact about a pair (a cost for each person and job, a distance) is a table indexed by both, and is looked up: `cost[person[j], j]`.

**3. Everything else is calculated.** Whether a truck is used, how many people are missing, the total cost: these follow from what is decided. Write them as expressions, where they are needed, even when the request calls them variables ("a binary variable says whether the truck is used"). **A `var` is free**: the solver gives it whatever value makes the goal best, unless a `constraint` ties it to the rest. So an array `used` of `var 0..1` that no constraint ties to the parcels is 0 everywhere, and the trucks cost nothing.
```
% Pay the fee of each truck that carries a parcel: calculated from where the parcels go.
solve minimize sum(t in TRUCK)(fee[t] * (exists(p in PARCEL)(truck[p] = t)));
```
If you do declare such a variable, tie it with an `=`, for every element:
```
constraint forall(t in TRUCK)(used[t] = bool2int(exists(p in PARCEL)(truck[p] = t)));
```

**4. What must hold?** Each requirement becomes a `constraint`. Leave one out, with a comment that says why, only when **no choice of values could break the requirement** (each parcel has one variable `truck`, so it goes in one truck). "Handled in the objective" is no reason for a limit, and neither is "it follows from the order": if you can think of values that break it, write the `constraint`. Write also what the request takes for granted: every job gets somebody; two talks in one room don't overlap; what is left this month is what was left last month, plus what is made, minus what is used. An amount that you calculate, such as what is missing or what is left, is never below 0 either, and nothing says so unless you write it: `constraint need[s] - sum(...)(...) >= 0`, or `max(0, ...)` in the goal. Otherwise the solver goes below 0 and earns from it.

**5. Check it as the solver would.** The solver looks for the cheapest plan that breaks no constraint, however absurd. What is it? If nothing done at all, or everything at the same time, or a cost of 0 passes, a requirement or a tie of step 3 is missing. If two requirements can't both hold (the demand must be met, and a missing person costs 100), the softer one is a cost, not a `constraint`.

## Items

A model is a sequence of items, each ending with a semicolon. Their order doesn't matter, nor do line breaks and indentation. Comments start with `%`.

| item | meaning |
|---|---|
| `int: n = 5;` | a parameter: a number. Also `float`, `bool`, `string` |
| `enum PERSON = {Vera, Wyn, Zed};` | a type with named values; the name is also the set of all of them |
| `set of int: DAY = 1..5;` | a set of numbers; also `{1, 3, 5}`, and `set of PERSON: seniors = {Vera, Zed};` |
| `array[SHIFT] of int: day = [1, 1, 2, 2];` | a list of values, one for each element of the index set, in its order |
| `array[AREA, SITE] of int: km = [\| 1, 2, 3 \| 4, 5, 6 \|];` | a table: one row per element of the first index set, separated by `\|` |
| `array[AREA] of set of SITE: sites = [{A, B, C}, {B, D}];` | a set for each element |
| `var 0..10: x;` | a decision variable: a whole number between bounds |
| `var PERSON: driver;` | a name that the solver determines |
| `var bool: open;` | a decision variable that is true or false |
| `var 0.0..10.0: y;` | a decision variable that may be fractional |
| `array[PERSON, SHIFT] of var 0..1: works;` | one decision variable for each combination |
| `var int: total = sum(p in PARCEL)(kg[p] * taken[p]);` | names an expression of decision variables, to use in several places |
| `constraint e;` | a requirement: a condition that must hold |
| `include "globals.mzn";` | needed once, to use `all_different` and other global constraints |
| `solve minimize e;`, `solve maximize e;` | the goal |
| `solve satisfy;` | when the request has no goal |
| `output [...];` | how to print a solution; not needed |

Write the items in this order: the `include`, the sets and enums, the data, the decision variables, the constraints, the `solve`. A model has exactly one `solve` item.

Every parameter needs its value in the model, as there is no data file: `int: n;` alone is an error. The number of values in an array must match its index set, and a list in brackets counts from 1: for an enum or `1..n` nothing else is needed, but for an index set that starts elsewhere wrap it, `array[0..3] of int: due = array1d(0..3, [5, 7, 4, 9]);`, and a table `array2d(0..3, 0..3, [...])`, with all its values in one list, row by row.

Names are letters, digits and `_`, starting with a letter: "Facility 1" is `Facility1`. A name is used once in the whole model: an enum's value can't also be the name of a parameter, a variable or another enum's value. The language's own words can't be names: `var`, `set`, `of`, `in`, `array`, `int`, `if`, `not`, `where`, `output`, `default`, `test`, `function`...

## Expressions

| form | value |
|---|---|
| `a[i]`, `m[i, j]` | an element of an array; the index may be a decision variable (`size[truck[p]]`), which gives a value that depends on the solver |
| `+ - *` | arithmetic on numbers |
| `x div y`, `x mod y`, `x^2` | whole-number division and remainder, and a power; `/` gives a fraction |
| `= != < <= > >=` | comparisons |
| `/\`, `\/`, `not`, `->`, `<->` | and, or, not, implies, if and only if |
| `x in S`, `not (x in S)` | whether a value is in a set: `x in {2, 4}`, `x in 1..3` |
| `A union B`, `A intersect B`, `A diff B`, `card(S)` | on sets; `card` is the number of elements |
| `abs(e)` | the absolute value |
| `if c then a else b endif` | one value or the other; the `endif` is required |
| `max(a, b)`, `max([a, b, c])`, and `min` | the largest, the smallest value |

A condition used as a number is 1 if it holds and 0 if not: `sum(p in PARCEL)(truck[p] = Big)` counts the parcels in the Big truck. `bool2int(c)` does it explicitly.

Use parentheses to group: `/\` binds tighter than `\/`, and both tighter than `->`.

## Loops and aggregates

A loop goes over a set, and may have several variables and a condition: `(p in PERSON, s in SHIFT where day[s] = 2)`.

| form | value |
|---|---|
| `forall(i in S)(c)` | the condition holds for every element |
| `exists(i in S)(c)` | it holds for at least one |
| `sum(i in S)(e)` | the sum; `sum(a)` of a whole array |
| `max(i in S)(e)`, `min(i in S)(e)` | the largest, the smallest value; `max(a)` of a whole array |
| `count(i in S)(c)` | how many elements meet the condition |
| `[e \| i in S where c]` | an array of the values, to use in `all_different([...])`, `max([...])` |
| `{e \| i in S where c}` | a set of the values, from parameters |

- Several variables: `forall(p in PERSON, s in SHIFT)(...)`. Two different elements, each pair once: `forall(i, j in TASK where i < j)(...)`.
- One loop inside another: `forall(s in SHIFT)(sum(p in PERSON)(works[p, s]) >= 1)`: for each shift, the sum over the people.
- After `where`, prefer tests on **parameters** (`day[s] = 2`). For a condition on decision variables use `->` in a `forall`, or multiply in a `sum`: `sum(p in PARCEL)(kg[p] * (truck[p] = Big))`.
- To fix one index, write its value: `works[Vera, s]`.

Global constraints, with `include "globals.mzn";`: `all_different([day[t] | t in TASK])`, all the values are different. `count(array, value)`, how many elements equal the value, needs no `include`.

## Known and unknown

- A `constraint` restricts decision variables. It may also use parameters: `day[s] = 1 \/ works[p, s] = 0`.
- Give every decision variable bounds, as tight as the request makes obvious: `var 0..100: x`, not `var int: x`. Without them the solver may be slow, or fail.
- The model is solved by an integer linear solver. Sums, comparisons, conditions, `max`, `min`, `abs` and arrays indexed by variables are all fine. Don't multiply two `var float`, or divide with `/` by a decision variable: multiply both sides instead. When amounts are whole numbers, use integers for them.
- Bounds on the variables are requirements too: a plan that needs a larger value isn't found.

## Idioms

Write each requirement's text in a comment above its constraint, and check that every condition in it (who, which shifts, how many) is in the constraint, and nothing from another requirement.

**One person, one shift.** Constrain that variable.
```
% Zed must work Monday morning.
constraint works[Zed, MonAM] = 1;
```

**A requirement on some shifts.** Pick them with `where`, and fix the other index. Keep every word of the requirement: here, both the person and the day.
```
% Wyn can't work on Tuesday.
constraint forall(s in SHIFT where day[s] = 2)(works[Wyn, s] = 0);
```

**"Only".** A person who only works some shifts doesn't work the others: pick the others, and set them to 0.
```
% Zed only works mornings.
constraint forall(s in SHIFT where part[s] != am)(works[Zed, s] = 0);
```

**How many, per group.** Loop over the groups with `forall`, and add up the variables of each group.
```
% Every afternoon shift needs two people.
constraint forall(s in SHIFT where part[s] = pm)(sum(p in PERSON)(works[p, s]) = 2);

% Nobody works twice on the same day.
constraint forall(p in PERSON, d in 1..2)(sum(s in SHIFT where day[s] = d)(works[p, s]) <= 1);
```

**Someone of a kind, per group.** Add up over the set of that kind.
```
% Every shift needs Vera or Zed.
constraint forall(s in SHIFT)(sum(p in {Vera, Zed})(works[p, s]) >= 1);
```

**The same sentence for many things.** When the request repeats a sentence with other names and numbers ("Area 1 needs 2 of the sites A, B and C. Area 2 needs 1 of the sites B and D. ..."), those are data: put them in arrays, and write the requirement once, in a `forall`.
```
enum SITE = {A, B, C, D};
array[SITE] of int: cost = [4, 2, 3, 5];

% For each area: how many sites it needs, and which ones can serve it.
set of int: AREA = 1..2;
array[AREA] of int: need = [2, 1];
array[AREA] of set of SITE: serves = [{A, B, C}, {B, D}];

array[SITE] of var 0..1: open;

% Each area is served by as many of its sites as it needs.
constraint forall(a in AREA)(sum(s in serves[a])(open[s]) >= need[a]);

solve minimize sum(s in SITE)(cost[s] * open[s]);
```
The same for a choice that each thing makes from a list of its own: `constraint forall(p in PERSON)(car[p] in likes[p]);`.

The other way round, the elements whose set holds a value: test the set after `where`.
```
enum TOPIC = {law, tax, audit};
enum COURSE = {Basics, Plus, Full};
array[COURSE] of set of TOPIC: topics = [{law, tax}, {tax, audit}, {law, tax, audit}];
array[COURSE] of var 0..1: taken;

% Every topic is in at least one course that is taken.
constraint forall(t in TOPIC)(sum(c in COURSE where t in topics[c])(taken[c]) >= 1);
```

**At most one, or none.** A variable always gets a value. When a thing may be left out ("at most one", "as many as possible", "may be rejected"), don't choose its partner: choose whether each pair happens, and forbid the pairs that aren't allowed.
```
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

**A shortage that costs.** When the request puts a price on what is missing, falling short is allowed: count it in the goal, and don't require the full number.
```
array[SHIFT] of int: need = [2, 1, 1, 2];

% Each person missing from a shift costs 50, each shift worked 8.
solve minimize sum(s in SHIFT)(50 * max(0, need[s] - sum(p in PERSON)(works[p, s])))
             + 8 * sum(p in PERSON, s in SHIFT)(works[p, s]);
```

**Different numbers for different groups.** One constraint for each number, or an array with a number for each element.
```
% Monday shifts need two people, the others one.
constraint forall(s in {MonAM, MonPM})(sum(p in PERSON)(works[p, s]) >= 2);
constraint forall(s in {TueAM, TuePM})(sum(p in PERSON)(works[p, s]) >= 1);
```

**One group's total.** A single `sum`, to compare with a number or another `sum`.
```
% Monday morning needs more people than Monday afternoon.
constraint sum(p in PERSON)(works[p, MonAM]) > sum(p in PERSON)(works[p, MonPM]);

% Vera works at least once.
constraint sum(s in SHIFT)(works[Vera, s]) >= 1;
```

**Every one of some.** Set each of them to 1.
```
% Zed works every Tuesday shift.
constraint forall(s in SHIFT where day[s] = 2)(works[Zed, s] = 1);
```

**Two people together.** Relate their variables, shift by shift.
```
% Vera and Wyn never work the same shift.
constraint forall(s in SHIFT)(works[Vera, s] + works[Wyn, s] <= 1);
```
```
% Vera and Wyn always work together.
constraint forall(s in SHIFT)(works[Vera, s] = works[Wyn, s]);
```

**Not both of two shifts.** Allow at most one of them; "and then" between two named shifts adds nothing.
```
% Nobody works the Monday afternoon and then the Tuesday morning.
constraint forall(p in PERSON)(works[p, MonPM] + works[p, TueAM] <= 1);
```

**The next day, every day.** When the rule repeats for every day, pick the pairs of shifts by their numbered days, with `+ 1`.
```
% Nobody works an afternoon and then the next morning.
constraint forall(p in PERSON, s, t in SHIFT where part[s] = pm /\ part[t] = am /\ day[t] = day[s] + 1)(
    works[p, s] + works[p, t] <= 1);
```
With an array indexed by numbered days, leave out the last one, which has no next: `forall(d in 1..n - 1)(x[d] + x[d + 1] <= 1)`. An index outside the array makes the condition around it false, and so the model has no plan.

**Values in increasing order.** Number the places, and let the solver choose the value of each: one constraint compares every place with the next. The last one has no next. With two groups, each in order, index by group and place, `price[g, i]`.
```
% Child, student, adult, premium: each ticket costs at least 3 more than the one before.
array[1..4] of var 5..40: price;
constraint forall(i in 1..3)(price[i + 1] >= price[i] + 3);
```

**Balance.** Spread the work as evenly as possible: minimize the largest total.
```
enum PERSON = {Vera, Wyn, Zed};
enum JOB = {Paint, Sand, Varnish, Clean};
array[JOB] of int: hours = [3, 2, 1, 4];
array[JOB] of var PERSON: who;

solve minimize max(p in PERSON)(sum(j in JOB)(hours[j] * (who[j] = p)));
```

**Order and dates, when the variable is a time.** One variable per task: its day.
```
include "globals.mzn";
enum TASK = {Review, Print, Layout, Pack};
array[TASK] of var 1..4: day;

% The draft is reviewed before it is printed, and printed on a different day from the layout.
constraint day[Review] < day[Print] /\ day[Print] != day[Layout];

% At most two tasks a day.
constraint forall(d in 1..4)(count(t in TASK)(day[t] = d) <= 2);

% Every task is on a different day.
constraint all_different([day[t] | t in TASK]);

solve minimize day[Pack];
```

**One at a time, in an order to choose.** Of two things that share a room or a machine, one ends before the other starts: an `\/` with both orders. A condition for each order, `start[a] < start[b] -> ...`, isn't enough: both could start at the same time.
```
enum TALK = {Opening, Demo, Panel};
array[TALK] of int: minutes = [40, 20, 30];
array[TALK] of var 0..120: start;

% The talks share one room.
constraint forall(a, b in TALK where a < b)(
    start[a] + minutes[a] <= start[b] \/ start[b] + minutes[b] <= start[a]);

% End as early as possible.
solve minimize max(t in TALK)(start[t] + minutes[t]);
```

**What is left from one period to the next.** One variable per period for what is made and one for what is left; a constraint ties each period to the one before, and the first to the start.
```
set of int: MONTH = 1..3;
array[MONTH] of int: need = [30, 50, 20];
array[MONTH] of int: price = [5, 7, 9];
array[MONTH] of var 0..60: made;
array[MONTH] of var 0..40: left;

% The need of each month is met; 10 are there at the start.
constraint left[1] = 10 + made[1] - need[1];
constraint forall(m in 2..3)(left[m] = left[m - 1] + made[m] - need[m]);

% Nothing is left at the end.
constraint left[3] = 0;

% Each piece costs its month's price, and 2 for each month it is kept.
solve minimize sum(m in MONTH)(price[m] * made[m] + 2 * left[m]);
```

**Things put in places, by name.** One variable per thing: the place it goes in. The total of a place adds up the things that are in it.
```
enum PARCEL = {Desk, Chair, Shelf};
array[PARCEL] of int: kg = [30, 8, 20];
enum TRUCK = {Small, Big};
array[PARCEL] of var TRUCK: truck;

% A truck carries at most 40 kg.
constraint forall(t in TRUCK)(sum(p in PARCEL)(kg[p] * (truck[p] = t)) <= 40);

% The Desk goes in the Big truck.
constraint truck[Desk] = Big;

% A parcel on the Small truck weighs at most 25 kg.
constraint forall(p in PARCEL)(truck[p] = Small -> kg[p] <= 25);

% Use as few trucks as possible: the trucks with any parcel.
solve minimize sum(t in TRUCK)(exists(p in PARCEL)(truck[p] = t));
```

**Only when a choice is made.** Write the condition on the variables, `->`, and the requirement. Use it only for a real condition: a constraint without it holds always.
```
% Whenever Vera works a morning, she also works that afternoon.
constraint forall(s, t in SHIFT where part[s] = am /\ part[t] = pm /\ day[s] = day[t])(
    works[Vera, s] = 1 -> works[Vera, t] = 1);
```

**A cost only past a limit** (early or late, over or under). `max(0, ...)` is the amount past it, and 0 on the other side: no condition needed.
```
enum TASK = {Review, Print};
array[TASK] of int: due = [3, 5];
array[TASK] of int: early_cost = [1, 2];
array[TASK] of int: late_cost = [5, 9];
array[TASK] of var 1..7: day;

% The two tasks are on days that are far enough apart.
constraint abs(day[Review] - day[Print]) >= 3;

% Each day early costs early_cost, each day late late_cost.
solve minimize sum(t in TASK)(early_cost[t] * max(0, due[t] - day[t]) + late_cost[t] * max(0, day[t] - due[t]));
```
The distance either way, at one rate, is `abs(day[t] - due[t])`.

**Two kinds of thing.** When something is known or decided about a thing on its own (a truck's size, whether a site is open), give it an array of its own, and index it with the choice that points to it.
```
enum PARCEL = {Desk, Chair, Shelf};
array[PARCEL] of int: kg = [30, 8, 20];
enum TRUCK = {Small, Big};
array[TRUCK] of int: size = [25, 60];
array[TRUCK] of int: price = [40, 70];
array[PARCEL] of var TRUCK: truck;
array[TRUCK] of var 0..1: hired;

% A parcel only goes on a hired truck, and fits in it.
constraint forall(p in PARCEL)(hired[truck[p]] = 1 /\ kg[p] <= size[truck[p]]);

% Pay as little as possible for the trucks.
solve minimize sum(t in TRUCK)(price[t] * hired[t]);
```

**A cost for each thing and place, and what a place costs.** The costs are a table indexed by both, looked up with the choice. Whether a place is used follows from the choices: calculate it. A separate variable for it that no constraint ties to them is free, and the solver makes it 0.
```
enum PARCEL = {Desk, Chair, Shelf};
enum TRUCK = {Small, Big};
array[PARCEL, TRUCK] of int: cost = [| 9, 6 | 3, 4 | 5, 5 |];
array[TRUCK] of int: fee = [40, 70];
array[PARCEL] of var TRUCK: truck;

% Pay for each parcel on its truck, and the fee of the trucks that carry a parcel.
solve minimize sum(p in PARCEL)(cost[p, truck[p]])
             + sum(t in TRUCK)(fee[t] * (exists(p in PARCEL)(truck[p] = t)));
```

**A route: stops in order.** One variable per stop, in order: the place visited there. A route that comes back has its start twice, as the first stop and as the last: a start and 3 more places are stops 0 to 4. The distances are a table indexed by two places. The length is the sum of the legs between consecutive stops.

> A van leaves the Yard, visits three shops, Baker, Smith and Cook, and comes back to the Yard. Distances in km: Yard-Baker 5, Yard-Smith 1, Yard-Cook 3, Baker-Smith 2, Baker-Cook 4, Smith-Cook 3, the same both ways.
> 1. The van visits each shop once.
> 2. The van starts and ends at the Yard.
> 3. Baker comes before Cook.
>
> Goal: the shortest route.

```
include "globals.mzn";
enum PLACE = {Yard, Baker, Smith, Cook};
array[PLACE, PLACE] of int: km = [| 0, 5, 1, 3
                                  | 5, 0, 2, 4
                                  | 1, 2, 0, 3
                                  | 3, 4, 3, 0 |];

% Three shops: stops 1 to 3. The Yard is fixed, before them and after them.
array[0..4] of var PLACE: stop;

% The van starts and ends at the Yard.
constraint stop[0] = Yard /\ stop[4] = Yard;

% The van visits each shop once.
constraint all_different([stop[i] | i in 0..3]);

% Baker comes before Cook.
constraint forall(i, j in 1..3 where i < j)(not (stop[i] = Cook /\ stop[j] = Baker));

% The shortest route.
solve minimize sum(i in 0..3)(km[stop[i], stop[i + 1]]);
```

**A value used in several places.** Name it as a variable with its expression.
```
% The number of shifts that are worked, at most 6.
var 0..12: total = sum(p in PERSON, s in SHIFT)(works[p, s]);
constraint total <= 6;
```

## Common mistakes

| wrong | right |
|---|---|
| `sum(p in PERSON) works[p, s] >= 1` | `sum(p in PERSON)(works[p, s]) >= 1`: the expression of a loop goes in parentheses |
| `forall(p in PERSON) { ... }` | `forall(p in PERSON)(...)`; there are no braces, and several conditions are joined with `/\` |
| `works[p][s]` | `works[p, s]` |
| `array[1..2, 1..2] of int: m = [[1, 2], [3, 4]];` | `m = [\| 1, 2 \| 3, 4 \|]` |
| `if x > 3 then y = 1` | `x > 3 -> y = 1` |
| `max(x, y, 3)` | `max([x, y, 3])`: more than two values go in a list |
| `enum DAY = {Mon, Tue};` and then `d + 1` | `set of int: DAY = 1..2;`: only numbers have a next one |
| `10 <= x <= 20` | `x >= 10 /\ x <= 20`, or `x in 10..20` |
| `constraint minimize cost;` | `solve minimize cost;` |
| two `solve` items | one, with the two goals added up or weighed |

## Names and numbers

- Give each kind of thing (people, shifts, trucks) an enum or a range of numbers, and each fact about it (a role, a weight, a price) an array indexed by it.
- Split names into the parts the requirements talk about: a shift `MonAM` has a `day`, 1, and a `part`, `am`, so that "mornings" is `part[s] = am` and "the next day" is `day[t] = day[s] + 1`.
- Number what has an order (days, weeks, slots) with `1..n` rather than an enum, so that `+ 1` and `<` work on it.
- Copy the numbers of the request into arrays, in the order of the index set, and don't compute with them by hand: write the formula.
- A group the request names, such as "the seniors", is a set: `set of PERSON: seniors = {Vera, Zed};`.
- Keep the request's own names for things, spelled as it spells them, in one word: "Facility 1" is `Facility1`. With many numbered things, a range is shorter: `set of int: FACILITY = 1..10;`. When the request counts from 0, still use `1..n` and take the first for its number 0, or wrap the lists with `array1d(0..n - 1, [...])`.
