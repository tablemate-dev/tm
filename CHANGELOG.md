# Changelog

Versions follow [Semantic Versioning](https://semver.org/). While the major number is 0 the language is unstable: a minor bump may change the language, a patch bump only fixes or optimizes. The current version lives in the `VERSION` file (`NUMBER DATE`); `make release VERSION=x.y.z` turns the "Unreleased" section into the new version's (see the README, "Version").

## Unreleased

- Fixed: in the brackets of a `SUM` or `COUNT`, a loop's value with no row in the table counts as nothing, where it was an error ("0 is not a value of Participant"): `MUSTBE ... WHENEVER COUNT(interest[Participant = p, Car = c]) = 0` works for a participant with no interests. A name that no table has, a value written in the brackets, and a loop none of whose values is in the column are still errors.
- The error for `x IN DOMAIN(...)` or `x NOT IN DOMAIN(...)` in a condition shows the `COUNT` to write instead; in a lookup's brackets, it points to a `GLOBAL`.
- New reference: assignment/optmath-172115.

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
