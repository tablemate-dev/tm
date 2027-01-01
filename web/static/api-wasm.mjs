// The static build's api.mjs (python -m web.build puts it in place of api.mjs): the same objects,
// with no server. The solver is src/service.pl in swipl-wasm, in a Web Worker (solver-worker.js);
// a call that takes too long is stopped by terminating the worker, which is then started again.
// Models are kept in the browser (localStorage); there is no assistant and no check against gold.

import { shapeTest, testedLabels, viewedName } from "./testing.mjs";
import { solveWithMiniZinc, anotherWithMiniZinc, loadMiniZinc } from "./minizinc.mjs";

const SECONDS = { check: 20, solve: 60, test: 30, view: 30, version: 20, another: 60, minizinc: 60, "minizinc-answer": 60 };
const FILES = "tablemate.files";

export async function loadConfig() {
    const config = await (await fetch("config.json")).json();         // {language, examples, version}
    return { ...config, stale: [], static: true };
}

export const llm = {
    async models() {
        return { models: [] };          // no assistant online: the page doesn't offer it
    },
    async *chat() {
        throw new Error("the assistant needs the local server");
    },
};

// --- the solver ------------------------------------------------------------------------------

let worker = null, ready = null, nextId = 0;
const pending = new Map();

function start() {
    worker = new Worker("solver-worker.js");
    ready = new Promise((resolve) => pending.set(0, { resolve }));       // solver-worker.js posts id 0 once loaded
    worker.onmessage = ({ data }) => {
        const call = pending.get(data.id);
        pending.delete(data.id);
        call?.resolve(data.result);
    };
    worker.onerror = (e) => {
        for (const call of pending.values()) call.resolve({ status: "error", error: `the solver failed: ${e.message}`, line: null });
        pending.clear();
        worker = null;
    };
}

// One call at a time to the worker, in order: a check typed during a solve waits for it, and its
// own time starts when it runs.
let last = Promise.resolve();

function call(action, model, data, signal) {
    const result = last.then(() => run(action, model, data, signal));
    last = result.catch(() => {});
    return result;
}

// One call, stopped after SECONDS[action] (counted once the solver has loaded), or by signal (an
// AbortError then). Either way the worker is terminated, as nothing else interrupts Prolog in it.
async function run(action, model, data, signal) {
    signal?.throwIfAborted();
    if (!worker) start();
    const loaded = await ready;
    if (!loaded.ok) {
        worker = null;
        return { status: "error", error: loaded.error, line: null };
    }
    signal?.throwIfAborted();
    return new Promise((resolve, reject) => {
        const id = ++nextId;
        const end = () => {
            clearTimeout(timer);
            signal?.removeEventListener("abort", abort);
        };
        const kill = () => {
            end();
            pending.delete(id);
            worker?.terminate();
            worker = null;
        };
        const abort = () => { kill(); reject(signal.reason); };
        const timer = setTimeout(() => { kill(); resolve({ timeout: true }); }, SECONDS[action] * 1000);
        signal?.addEventListener("abort", abort);
        pending.set(id, { resolve: (result) => { end(); resolve(result); } });
        worker.postMessage({ id, action, model, data });
    });
}

// A solve or a test that ran out of time: the model as checked, with no answer.
async function orTimeout(result, model) {
    if (!result.timeout) return result;
    const checked = await call("check", model);
    if (checked.timeout || checked.status !== "ok") return checked.timeout ? { status: "error", error: "the solver did not stop", line: null } : checked;
    return { ...checked, answer: { status: "timeout" }, rules_out: null };
}

// What MiniZinc needs of Prolog (minizinc.mjs).
const prolog = {
    model: async (text, keep, goal, signal) => orTimeout(await call("minizinc", text, { keep, goal }, signal), text),
    answer: async (text, found, signal) => orTimeout(await call("minizinc-answer", text, found, signal), text),
};

// solve and test take an AbortSignal: aborted, they throw an AbortError and the solver stops.
export const solver = {
    // Resolves when SWI-Prolog has loaded in its worker (the page waits for it under its loading cover).
    async ready() {
        if (!worker) start();
        await ready;
    },
    // The version of SWI-Prolog it runs on ("10.1.21"), or null.
    async version() {
        return (await call("version"))?.version ?? null;
    },
    async check(model) {
        const result = await call("check", model);
        return result.timeout ? { status: "error", error: "reading the model took too long", line: null } : result;
    },
    async solve(model, signal) {
        return orTimeout(await call("solve", model, undefined, signal), model);
    },
    // The same answer from MiniZinc (minizinc.mjs).
    async solveMiniZinc(model, signal) {
        return solveWithMiniZinc(model, prolog, loadMiniZinc, signal);
    },
    // Another plan for a model, as good as those found and different: wanted is {best, plans}, their objectives and the
    // values of each. The answer's status is sat, none (there is no other) or timeout.
    async another(model, wanted, minizinc, signal) {
        return minizinc ? anotherWithMiniZinc(model, prolog, wanted, loadMiniZinc, signal) : orTimeout(await call("another", model, wanted, signal), model);
    },
    async test(model, blocks, signal) {
        const view = viewedName(blocks);
        if (view) {
            const result = await call("view", model, view, signal);
            return shapeTest(result.timeout ? { status: "error", error: "it took too long", line: null } : result, blocks);
        }
        return shapeTest(await orTimeout(await call("test", model, testedLabels(blocks), signal), model), blocks);
    },
};

export const judge = {
    available: false,
    async verdict() {
        return { status: "none", note: "Checking against the correct answer needs the local server." };
    },
};

// --- models, in the browser ------------------------------------------------------------------

const all = () => JSON.parse(localStorage.getItem(FILES) || "{}");
const keep = (files) => localStorage.setItem(FILES, JSON.stringify(files));

export const store = {
    async list(query = "") {
        const q = query.trim().toLowerCase();
        return Object.values(all())
            .filter((f) => !q || [f.title, f.request, f.draft, ...(f.messages || []).map((m) => m.content)]
                .some((t) => (t || "").toLowerCase().includes(q)))
            .map(({ id, title, pinned, created, updated }) => ({ id, title, pinned, created, updated }))
            .sort((a, b) => (b.updated || "").localeCompare(a.updated || ""));
    },
    async get(id) {
        const file = all()[id];
        if (!file) throw new Error("no such model");
        return file;
    },
    async save(file) {
        const files = all();
        files[file.id] = file;
        keep(files);
        return { ok: true };
    },
    async remove(id) {
        const files = all();
        delete files[id];
        keep(files);
        return { ok: true };
    },
};
