# Third-party material

tablemate is under the MIT License ([LICENSE](LICENSE)), except for the material listed here, which keeps its own license.

## In the playground

| What | Where | License |
|---|---|---|
| [SWI-Prolog](https://www.swi-prolog.org/), as [swipl-wasm](https://github.com/SWI-Prolog/npm-swipl-wasm) | the static build, `web/dist/swipl/` (from `web/node_modules`) | BSD-2-Clause, copied with it as `swipl/LICENSE.txt` |
| [CodeMirror](https://codemirror.net/) and [Lezer](https://lezer.codemirror.net/) | `web/static/vendor/codemirror.js` | MIT: [LICENSE-codemirror](web/static/vendor/LICENSE-codemirror), [LICENSE-lezer](web/static/vendor/LICENSE-lezer) |
| [Google Sans](https://github.com/googlefonts/googlesans) | `web/static/fonts/` | SIL Open Font License 1.1: [LICENSE-google-sans](web/static/fonts/LICENSE-google-sans) |
| [JetBrains Mono](https://github.com/JetBrains/JetBrainsMono) | `web/static/fonts/` | SIL Open Font License 1.1: [LICENSE-jetbrains-mono](web/static/fonts/LICENSE-jetbrains-mono) |

## Problem texts from the collections

80 files in `problems/` (and the requests in the comments of their reference models, such as `models/assignment/optmath_33115.tm`) are the collections' texts, verbatim; the file name starts with the source. They are not under the MIT License. The playground shows them as examples, and the static build includes them.

| Source | Files | Taken from | License |
|---|---|---|---|
| OptMATH (Lu et al., ICML 2025) | `optmath-*` | [OptMATH-Train](https://github.com/optsuite/OptMATH) | Apache-2.0 |
| hakank's models, MAMO, NLP4LP, CSPLib, ComplexOR | `hakank-*`, `mamo-*`, `nlp4lp-*`, `csplib-*`, `complexor-*` | [text2zinc](https://huggingface.co/datasets/skadio/text2zinc) | CC BY 4.0 (text2zinc); each original source keeps its own terms |

The gold answers of these problems (`bench/gold/`) are the collections' optimal values, re-solved independently (`bench/collect.py`).
