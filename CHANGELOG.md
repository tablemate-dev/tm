# Changelog

Versions follow [Semantic Versioning](https://semver.org/). While the major number is 0 the language is unstable: a minor bump may change the language, a patch bump only fixes or optimizes. The current version lives in the `VERSION` file (`NUMBER DATE`); `make release VERSION=x.y.z` turns the "Unreleased" section into the new version's (see the README, "Version").

## 0.1.1 (2026-12-18)

- The first tagged version (release), with updated Playground palette and versioning.

## 0.1.0 (2026-12-18)

- The first version: the tablemate language (`docs/language.md`), translated to SWI-Prolog's CLP(FD) by `src/ir.pl` and solved with the library `src/tablemate.pl`; the reference models in `models/`; the benchmark in `bench/`; the playground (`web/`, with an optional local assistant) and its static build, published at https://tablemate-dev.github.io/tm/; the VS Code extension (`tools/vscode-tablemate`).
