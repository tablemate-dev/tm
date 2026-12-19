# Changelog

Versions follow [Semantic Versioning](https://semver.org/). While the major number is 0 the language is unstable: a minor bump may change the language, a patch bump only fixes or optimizes. The current version lives in the `VERSION` file (`NUMBER DATE`); `make release VERSION=x.y.z` turns the "Unreleased" section into the new version's (see the README, "Version").

## Unreleased

- Fixed: a lookup used as a value (`t[...].Col`) could get the hidden name of a row the model names. With rows called `aircraft_0`, `aircraft_1` in a table `aircraft`, `MUSTBE aircraft[Name = aircraft_1].X >= ... WHENEVER aircraft[Name = aircraft_0].Order = 1` failed with "aircraft_1 is a row" (the condition's lookup had taken `aircraft_1`). Lookup rows now skip any name the model uses, in any case.
- `docs/language.md` (the LLM's prompt): a new idiom, "A cost only past a limit", with `MAX(0, ...)` for early/late penalties and `MAX(e, -e)` for a distance either way.

## 0.1.1 (2026-12-18)

- The first tagged version (release), with updated Playground palette and versioning.

## 0.1.0 (2026-12-18)

- The first version: the tablemate language (`docs/language.md`), translated to SWI-Prolog's CLP(FD) by `src/ir.pl` and solved with the library `src/tablemate.pl`; the reference models in `models/`; the benchmark in `bench/`; the playground (`web/`, with an optional local assistant) and its static build, published at https://tablemate-dev.github.io/tm/; the VS Code extension (`tools/vscode-tablemate`).
