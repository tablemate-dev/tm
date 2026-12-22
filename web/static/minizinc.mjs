// The second solver: MiniZinc with HiGHS, a mixed-integer solver, in the browser (WebAssembly), for
// problems that are mostly sums and costs. Prolog writes the model's MiniZinc and checks the plan
// that comes back (src/minizinc.pl), through prolog, api.mjs's two calls:
//
//     model(text, keep, goal, signal)   the model as checked, with minizinc: its MiniZinc text, or
//                                       null if it already has no plan. keep: the places of the
//                                       constraints to include, or null for all; goal: with the objective
//     answer(text, found, signal)       the answer, from {values} or {conflict: places}
//
// The package (6 MB compressed) is fetched the first time it is used.

const SECONDS = 60;
// the gaps at which HiGHS may call a plan optimal: none, as the values are integers
const OPTIONS = { solver: "highs", relGap: 0, absGap: 0.5 };

let loading = null;

export function loadMiniZinc(base = "minizinc/") {
    loading ??= (async () => {
        const MiniZinc = await import(new URL(`${base}minizinc.mjs`, document.baseURI));
        await MiniZinc.init();
        return MiniZinc;
    })();
    loading.catch(() => { loading = null; });       // a failed download is tried again
    return loading;
}

const PLAN = new Set(["OPTIMAL_SOLUTION", "ALL_SOLUTIONS"]);

// One solve: {values}, {none: true} if there is no plan, or {timeout: true}. With an objective, a
// plan not known to be the best one is no answer, as with CLP(FD).
async function run(MiniZinc, text, goal, milliseconds, signal) {
    if (text === null) return { none: true };
    if (milliseconds <= 0) return { timeout: true };
    const model = new MiniZinc.Model();
    model.addFile("model.mzn", text);
    const solve = model.solve({ options: { ...OPTIONS, "time-limit": Math.ceil(milliseconds) } });
    let values = null, late = false;
    solve.on("solution", (s) => { values = s.output.json.plan; });
    const abort = () => solve.cancel();
    const timer = setTimeout(() => { late = true; abort(); }, milliseconds + 2000);     // if it doesn't stop itself
    signal?.addEventListener("abort", abort);
    try {
        const { status } = await solve;
        if (values && (PLAN.has(status) || (!goal && status === "SATISFIED"))) return { values };
        if (status === "UNSATISFIABLE") return { none: true };
        if (late || status === "UNKNOWN" || status === "SATISFIED") return { timeout: true };
        throw new Error(`MiniZinc ended with ${status}`);
    } catch (e) {
        signal?.throwIfAborted();
        if (late) return { timeout: true };
        throw e;
    } finally {
        clearTimeout(timer);
        signal?.removeEventListener("abort", abort);
    }
}

// The answer to a model, as solver.solve gives it. With no plan, the conflict is found as in
// tablemate.pl: each constraint is left out if the others still can't hold together; if time runs
// out, the ones left are still a conflict, not the smallest.
export async function solveWithMiniZinc(text, prolog, load = loadMiniZinc, signal, seconds = SECONDS) {
    signal?.throwIfAborted();
    const checked = await prolog.model(text, null, true, signal);
    if (checked.status !== "ok" || checked.answer) return checked;
    let MiniZinc;
    try {
        MiniZinc = await load();
    } catch (e) {
        return { status: "error", error: `MiniZinc did not load: ${e.message}`, line: null };
    }
    signal?.throwIfAborted();
    const end = Date.now() + seconds * 1000;
    const { minizinc, ...rest } = checked;
    try {
        const found = await run(MiniZinc, minizinc, checked.objective, end - Date.now(), signal);
        if (found.timeout) return { ...rest, answer: { status: "timeout" } };
        if (found.values) return await prolog.answer(text, { values: found.values }, signal);
        let conflict = checked.constraints.map((_, i) => i);
        for (const place of [...conflict]) {
            const others = conflict.filter((i) => i !== place);
            const part = await prolog.model(text, others, false, signal);
            if (part.status !== "ok" || part.answer) break;
            const without = await run(MiniZinc, part.minizinc, false, end - Date.now(), signal);
            if (without.timeout) break;
            if (without.none) conflict = others;
        }
        return await prolog.answer(text, { conflict }, signal);
    } catch (e) {
        signal?.throwIfAborted();
        return { status: "error", error: `MiniZinc failed: ${e.message || e}`, line: null };
    }
}
