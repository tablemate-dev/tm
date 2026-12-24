#!/usr/bin/env node
// A model written in MiniZinc, solved by HiGHS, as bench/judge.py needs it (export):
//
//     node bench/minizinc/solve.mjs [--seconds N] MODEL.mzn
//
// One line of JSON: {status: "ok", objective: {sense} or null, answer: {status, objective}}, the
// answer's status being sat (with the optimum), unsat, unbounded, timeout, or failed, with its error,
// when the solver itself fails; or {status: "error", error}, MiniZinc's message for the model.
// The package is the playground's (npm install --prefix web), as in src/answer_minizinc.mjs.

import { readFileSync } from "node:fs";
import { parseArgs } from "node:util";
import { loadInNode } from "../../src/answer_minizinc.mjs";

// The gaps at which HiGHS may call a plan optimal: none. Objectives may be fractional here, so the
// 0.5 that is enough for tablemate's whole numbers isn't.
const OPTIONS = { solver: "highs", relGap: 0, absGap: 1e-6, "output-objective": true };
const NONE = { UNSATISFIABLE: "unsat", UNBOUNDED: "unbounded", UNSAT_OR_UNBOUNDED: "unbounded" };

// Whether the model minimizes or maximizes, which the results don't say: read in its solve item.
function senseOf(text) {
    const code = text.replace(/"(?:\\.|[^"\\])*"|%[^\n]*|\/\*[^]*?\*\//g, " ");
    const goal = /\bsolve\b[^;]*?\b(minimize|maximize|satisfy)\b/.exec(code)?.[1];
    return goal === "minimize" ? "min" : goal === "maximize" ? "max" : null;
}

// MiniZinc's message, with the model's line and its text, as the command line shows them.
function errorText({ what, message, location }, text) {
    const line = location?.filename === "model.mzn" ? location.firstLine : null;
    const code = line && text.split("\n")[line - 1]?.trim();
    return `${line ? `line ${line}: ` : ""}${what}: ${message.trim()}${code ? `\n    ${code}` : ""}`;
}

async function solve(text, seconds) {
    const MiniZinc = await loadInNode();
    const model = new MiniZinc.Model();
    model.addFile("model.mzn", text);
    const run = model.solve({ options: { ...OPTIONS, "time-limit": Math.ceil(seconds * 1000) } });
    let value = null, error = null, late = false;
    run.on("solution", (s) => { value = s.output.json?._objective ?? null; });
    run.on("error", (e) => { error ??= e; });
    const timer = setTimeout(() => { late = true; run.cancel(); }, seconds * 1000 + 2000);      // if it doesn't stop itself
    const sense = senseOf(text);
    let answer;
    try {
        const { status } = await run;
        if (status === "OPTIMAL_SOLUTION" || status === "ALL_SOLUTIONS" || (!sense && status === "SATISFIED")) {
            const whole = value === null ? null : Math.round(value);
            answer = { status: "sat", objective: value !== null && Math.abs(value - whole) < 1e-5 ? whole : value };
        } else answer = { status: NONE[status] ?? "timeout" };
    } catch (e) {
        if (error && !late) return { status: "error", error: errorText(error, text) };
        answer = late ? { status: "timeout" } : { status: "failed", error: `MiniZinc failed: ${e.message || e}` };
    } finally {
        clearTimeout(timer);
    }
    return { status: "ok", objective: sense && { sense }, answer };
}

const { values, positionals: [file] } = parseArgs({ allowPositionals: true, options: { seconds: { type: "string", default: "60" } } });
const result = await solve(readFileSync(file, "utf8"), Number(values.seconds)).catch((e) =>
    ({ status: "ok", objective: null, answer: { status: "failed", error: `MiniZinc failed: ${e.message || e}` } }));
process.stdout.write(`${JSON.stringify(result)}\n`, () => process.exit(0));
