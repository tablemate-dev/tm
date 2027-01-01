// The solver of the static build, in a Web Worker: src/service.pl in swipl-wasm, as the server runs
// it with swipl. A message {id, action: "check" | "solve" | "test" | "view" | "another" | "minizinc" | "minizinc-answer",
// model, data} (data as service_main.pl's last argument) gets the reply
// {id, result}, result being service.pl's dict; {id, action: "version"} gets {version: "10.1.21"}. The page stops a solve that takes too long by
// terminating the worker (api-wasm.mjs).

importScripts("swipl/swipl-web.js");

const ready = (async () => {
    const swipl = await SWIPL({ arguments: ["-q"], locateFile: (file) => `swipl/${file}` });
    const files = await (await fetch("prolog/files.json")).json();
    swipl.FS.mkdir("/tm");
    swipl.FS.mkdir("/tm/src");
    for (const file of files) swipl.FS.writeFile(`/tm/src/${file}`, await (await fetch(`prolog/${file}`)).text());
    const loaded = swipl.prolog.query("use_module('/tm/src/service'), use_module(library(json)), create_prolog_flag(tablemate_files, false, [])").once();
    if (!loaded || loaded.error) throw new Error(`the solver did not load: ${loaded?.message || loaded?.error || "no answer"}`);
    return swipl;
})();

// The page waits for this first message (id 0) before it times any call.
ready.then(() => postMessage({ id: 0, result: { ok: true } }),
           (e) => postMessage({ id: 0, result: { ok: false, error: String(e.message || e) } }));

const GOALS = { check: "check_model(F, D)", solve: "solve_model(F, D)", test: "test_model(F, Data, D)",
                view: "view_model(F, Data, D)", another: "another_model(F, Data, D)",
                minizinc: "minizinc_model(F, Data, D)", "minizinc-answer": "minizinc_answer(F, Data, D)" };

onmessage = async ({ data: { id, action, model, data } }) => {
    let result;
    try {
        const swipl = await ready;
        if (action === "version") {
            const v = swipl.prolog.query("current_prolog_flag(version, V)").once().V;      // 100121
            postMessage({ id, result: { version: `${Math.floor(v / 10000)}.${Math.floor(v / 100) % 100}.${v % 100}` } });
            return;
        }
        swipl.FS.writeFile("/tm/model.tm", model);
        const answer = swipl.prolog.query(`atom_json_dict(DataJson, Data, []), ${GOALS[action]}, atom_json_dict(J, D, [width(0)])`,
                                          { F: "/tm/model.tm", DataJson: JSON.stringify(data ?? []) }).once();
        result = answer?.J ? JSON.parse(answer.J)
            : { status: "error", error: `the solver gave no answer${answer?.error ? `: ${answer.message || answer.error}` : ""}`, line: null };
    } catch (e) {
        result = { status: "error", error: String(e.message || e), line: null };
    }
    postMessage({ id, result });
};
