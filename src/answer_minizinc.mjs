#!/usr/bin/env node
// Command line: a tablemate model's best plan, or a minimal conflict, from HiGHS through MiniZinc,
// as src/answer.pl gives it from CLP(FD).
//
//     node src/answer_minizinc.mjs [--seconds N] [--json] MODEL.tm...
//
// --seconds is the limit for each model (60); --json prints one line per model, src/service.pl's
// dict with the model's file, and in the answer values, the plan's chosen values in the order of
// the tables' cells (names as their numbers), as bench/export.pl gives them. The exit status is 1 if a model has an error, 2 for a wrong call.
//
// It is the playground's solver (web/static/minizinc.mjs): Prolog (swipl, on the PATH) writes the
// MiniZinc and checks the plan, and the WebAssembly package solves it, so MiniZinc itself needn't be
// installed, only the package: npm install --prefix web (or make deps).

import { execFile } from "node:child_process";
import { existsSync, realpathSync } from "node:fs";
import { fileURLToPath, pathToFileURL } from "node:url";
import { parseArgs } from "node:util";
import { Worker as Thread } from "node:worker_threads";
import { solveWithMiniZinc } from "../web/static/minizinc.mjs";
import { objectivesOf, settledText } from "../web/static/prompts.mjs";

const here = (path) => fileURLToPath(new URL(path, import.meta.url));
const SERVICE = here("service_main.pl");
const PACKAGE = here("../web/node_modules/minizinc/dist/");
const USAGE = "usage: node src/answer_minizinc.mjs [--seconds N] [--json] MODEL.tm...";

// --- MiniZinc in Node ------------------------------------------------------------------------

// The package's worker script is written for a browser's Worker: this runs it in a thread that has
// the few globals it uses.
const THREAD = `
const { parentPort, workerData } = require("node:worker_threads");
globalThis.postMessage = (data) => parentPort.postMessage(data);
globalThis.addEventListener = (type, listener) => parentPort.on(type, (data) => listener({ data }));
const file = workerData + "minizinc-worker.js";
const code = require("node:fs").readFileSync(file, "utf8");
new Function("require", "__filename", "__dirname", code)(require, file, workerData);
`;

class NodeWorker {
    constructor() {
        this.thread = new Thread(THREAD, { eval: true, workerData: PACKAGE });
        this.thread.on("message", (data) => this.onmessage?.({ data }));
        this.thread.on("error", (e) => this.onmessage?.({ data: { type: "exit", code: -1, message: e.message } }));
    }
    postMessage(data) { this.thread.postMessage(data); }
    addEventListener(type, listener, { once = false } = {}) {
        this.thread[once ? "once" : "on"](type, (data) => listener({ data }));
    }
    terminate() { this.thread.terminate(); }
}

let loading = null;

export function loadInNode() {
    loading ??= (async () => {
        if (!existsSync(`${PACKAGE}minizinc.wasm`)) throw new Error("its package is missing: run npm install --prefix web");
        globalThis.Worker = NodeWorker;
        const MiniZinc = await import(pathToFileURL(`${PACKAGE}minizinc.mjs`));
        await MiniZinc.init({ wasmURL: `${PACKAGE}minizinc.wasm`, dataURL: `${PACKAGE}minizinc.data`, numWorkers: 1 });
        return MiniZinc;
    })();
    return loading;
}

// --- one model -------------------------------------------------------------------------------

// service_main.pl's answer: an action on a model file, with its data.
function prolog(action, file, seconds, data) {
    return new Promise((resolve) => {
        execFile("swipl", [SERVICE, action, file, String(seconds), JSON.stringify(data)], { maxBuffer: 2 ** 30 },
                 (error, stdout, stderr) => {
            try {
                resolve(JSON.parse(stdout.trim().split("\n").at(-1)));
            } catch {
                resolve({ status: "error", error: (stderr || error?.message || "no output").trim(), line: null });
            }
        });
    });
}

export async function solveFile(file, seconds = 60) {
    let values = null;
    const result = await solveWithMiniZinc(file, {
        model: (f, keep, goal) => prolog("minizinc", f, seconds, { keep, goal }),
        answer: (f, found) => {
            values = found.values;
            return prolog("minizinc-answer", f, seconds, found);
        },
    }, loadInNode, undefined, seconds);
    if (result.answer?.status === "sat") result.answer.values = values;
    return result;
}

// The answer as src/answer.pl prints it.
export function answerText(result) {
    if (result.status !== "ok") return result.error;
    const { status, tables, conflict } = result.answer;
    const leftOut = result.left_out?.length ? [`left out: ${result.left_out.join(", ")}`] : [];
    if (status === "timeout") {
        const settled = settledText(result);
        return [`No answer in time${settled && `: ${settled}`}.`, ...leftOut].join("\n");
    }
    if (status === "unsat")
        return [...(conflict.length ? ["No plan. These constraints cannot hold together:", ...conflict.map((c) => `  ${c}`)]
            : ["No plan, even with no constraint: check the tables."]), ...leftOut].join("\n");
    const lines = tables.flatMap((t) => t.rows.map((row) => `  [${[...(t.name ? [t.name] : []), ...row.map((v) => (Array.isArray(v) ? `[${v}]` : v))]}]`));
    for (const { name, value } of objectivesOf(result)) lines.push(`objective${name ? ` (${name})` : ""}: ${value}`);
    return [...lines, ...leftOut].join("\n");
}

async function main() {
    let options, files;
    try {
        ({ values: options, positionals: files } = parseArgs({
            allowPositionals: true, options: { seconds: { type: "string", default: "60" }, json: { type: "boolean" }, help: { type: "boolean", short: "h" } },
        }));
    } catch (e) {
        console.error(`${e.message}\n${USAGE}`);
        return 2;
    }
    if (options.help) {
        console.log(USAGE);
        return 0;
    }
    const seconds = Number(options.seconds);
    const wrong = !files.length ? "no model given" : !(seconds > 0) ? "--seconds takes a number above 0"
        : files.filter((f) => !f.endsWith(".tm")).map((f) => `${f} is not a .tm model`)[0];
    if (wrong) {
        console.error(`${wrong}\n${USAGE}`);
        return 2;
    }
    let status = 0;
    for (const file of files) {
        const result = existsSync(file) ? await solveFile(file, seconds) : { status: "error", error: "no such file", line: null };
        if (result.status !== "ok") status = 1;
        if (options.json) console.log(JSON.stringify({ file, ...result }));
        else if (result.status !== "ok") console.error(`${file}: ${result.error}`);
        else console.log(`${file}\n${answerText(result)}`);
    }
    return status;
}

// Exits by itself: idle MiniZinc threads would keep Node running. Not before the output is written.
if (process.argv[1] && realpathSync(process.argv[1]) === fileURLToPath(import.meta.url)) {
    const status = await main();
    process.stdout.write("", () => process.stderr.write("", () => process.exit(status)));
}
