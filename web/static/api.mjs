// Everything the page asks of the outside world, behind four objects: llm, solver, judge and store.
// These call web/server.py. A static (WASM) build replaces only this file: solver would load
// src/service.pl into swipl-wasm (check_model/2, solve_model/2 return the same dicts), llm would
// call Ollama directly (OLLAMA_ORIGINS set), store would keep threads in IndexedDB, and judge
// would be left out (or read precomputed answers).

import { shapeTest, testedLabels, viewedName } from "./testing.mjs";
import { solveWithMiniZinc, anotherWithMiniZinc, loadMiniZinc } from "./minizinc.mjs";

async function json(response) {
    const data = await response.json().catch(() => ({}));
    if (!response.ok) throw new Error(data.error || `${response.status} ${response.statusText}`);
    return data;
}

const post = (url, body, signal) =>
    fetch(url, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body), signal });

export async function loadConfig() {
    return json(await fetch("/api/config"));          // {language, examples: [{domain, id, text}], prolog, version}
}

export const llm = {
    // {models: [name], error?}
    async models() {
        return json(await fetch("/api/models"));
    },
    // Yields {content} pieces of the reply, then {done: true, stats}.
    async *chat(model, messages, signal) {
        const response = await post("/api/chat", { model, messages }, signal);
        if (!response.ok) await json(response);
        const reader = response.body.getReader();
        const decoder = new TextDecoder();
        let buffer = "";
        for (;;) {
            const { value, done } = await reader.read();
            if (done) break;
            buffer += decoder.decode(value, { stream: true });
            let nl;
            while ((nl = buffer.indexOf("\n")) >= 0) {
                const line = buffer.slice(0, nl).trim();
                buffer = buffer.slice(nl + 1);
                if (!line) continue;
                const data = JSON.parse(line);
                if (data.error) throw new Error(data.error);
                if (data.message?.content) yield { content: data.message.content };
                if (data.done)
                    yield { done: true, stats: { prompt_tokens: data.prompt_eval_count, output_tokens: data.eval_count,
                                                 seconds: (data.total_duration || 0) / 1e9 } };
            }
        }
    },
};

// What MiniZinc needs of Prolog (minizinc.mjs).
const prolog = {
    model: async (text, keep, goal, signal) => json(await post("/api/minizinc", { model: text, keep, goal }, signal)),
    answer: async (text, found, signal) => json(await post("/api/minizinc-answer", { model: text, found }, signal)),
};

// solve and test take an AbortSignal: aborted, they throw an AbortError and the solver stops.
export const solver = {
    // Resolves when the solver can take a model (the server's is always there).
    async ready() {},
    // The version of SWI-Prolog it runs on: the server's config says it (prolog), so null here.
    async version() {
        return null;
    },
    async check(model) {
        return json(await post("/api/check", { model }));
    },
    async solve(model, signal) {
        return json(await post("/api/solve", { model }, signal));
    },
    // The same answer from MiniZinc, in the page (minizinc.mjs), when config.minizinc says it is there.
    async solveMiniZinc(model, signal) {
        return solveWithMiniZinc(model, prolog, loadMiniZinc, signal);
    },
    // Another plan for a model, as good as those found and different: wanted is {best, plans}, their objectives and the
    // values of each. The answer's status is sat, none (there is no other) or timeout.
    async another(model, wanted, minizinc, signal) {
        return minizinc ? anotherWithMiniZinc(model, prolog, wanted, loadMiniZinc, signal) : json(await post("/api/another", { model, wanted }, signal));
    },
    // A model with the blocks being tested ({kind, label}): whether it reads, and what the
    // blocks do to the plans (testing.mjs, on src/service.pl's test_model/3, or view_model/3 for a GLOBAL's name).
    async test(model, blocks, signal) {
        return shapeTest(await json(await post("/api/test", { model, labels: testedLabels(blocks), view: viewedName(blocks) }, signal)), blocks);
    },
};

// The plan a model found (solver.solve's answer), against its example problem's gold
// (bench/verdict.py). Needs the server: the judge runs CPMpy and OR-Tools.
export const judge = {
    async verdict(answer, domain, id) {
        return json(await post("/api/judge", { answer, domain, id }));
    },
};

export const store = {
    async list(query = "") {
        return json(await fetch(`/api/threads${query ? `?q=${encodeURIComponent(query)}` : ""}`));
    },
    async get(id) {
        return json(await fetch(`/api/threads/${id}`));
    },
    async save(thread) {
        return json(await fetch(`/api/threads/${thread.id}`, { method: "PUT", headers: { "Content-Type": "application/json" },
                                                                body: JSON.stringify(thread) }));
    },
    async remove(id) {
        return json(await fetch(`/api/threads/${id}`, { method: "DELETE" }));
    },
};
