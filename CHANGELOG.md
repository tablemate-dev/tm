# Changelog

Versions follow [Semantic Versioning](https://semver.org/). While the major number is 0 the language is unstable: a minor bump may change the language, a patch bump only fixes or optimizes. The current version lives in the `VERSION` file (`NUMBER DATE`); `make release VERSION=x.y.z` turns the "Unreleased" section into the new version's (see the README, "Version").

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
