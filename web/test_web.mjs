// node --test web/
import test from "node:test";
import assert from "node:assert/strict";
import { merge, splitBlocks, isModel, changes, describeChanges, proposalOf, compare, applied, blockAt, blockInfoAt, reviewChanges, corrections, lineChanges } from "./static/draft.mjs";
import { render } from "./static/markdown.mjs";
import { shapeTest, viewedName, viewTable } from "./static/testing.mjs";
import { durationText, gridsOf, gridText, linedUp, rowsText } from "./static/grid.mjs";
import { shareLink, readShare } from "./static/share.mjs";
import { scan, mistyped } from "./static/tablemate-lang.mjs";
import { createRequire } from "node:module";
import { readFileSync, readdirSync } from "node:fs";
import { MAPS, copiesText, factsText, fixedText, unlimitedText, llmMessages, verdictText, resultText, testText } from "./static/prompts.mjs";
import { LOOK, saysRight, secondLook, unread } from "./static/second-look.mjs";
import { TALKING, UNDERSTAND, understanding, understandingMessages } from "./static/understanding.mjs";
import { DECIDING, STEPS, deciding, tablesOf, tablesOnly } from "./static/tables-first.mjs";
import { llmLine } from "./static/about.mjs";
import { answerOf, answerText, asked, attempt, factsOf, tally, verdictOf, vote } from "./static/voting.mjs";
import { anotherWithMiniZinc, solveWithMiniZinc } from "./static/minizinc.mjs";

const TABLE = 'TABLE chores\n  KNOWN Chore IN (a, b)\n  UNKNOWN Day IN 1..3\n';

test("a proposal replaces the blocks it redefines and adds the others in order", () => {
    const draft = TABLE + '\nCONSTRAINT One_a_day\n  MUSTBE 1 = 1\n\nOBJECTIVE Low\n  MINIMIZE 1\n';
    const proposal = '# the second requirement\nCONSTRAINT Two\n  MUSTBE 2 = 2\n\nCONSTRAINT One_a_day\n  MUSTBE 3 = 3\n';
    const { text, replaced, added } = merge(draft, proposal);
    assert.deepEqual(replaced, ["CONSTRAINT One_a_day"]);
    assert.deepEqual(added, ["CONSTRAINT Two"]);
    assert.deepEqual(splitBlocks(text).blocks.map((b) => b.key),
                     ["TABLE chores", "CONSTRAINT One_a_day", "CONSTRAINT Two", "OBJECTIVE"]);
    assert.match(text, /MUSTBE 3 = 3/);
    assert.match(text, /# the second requirement\nCONSTRAINT Two/);
});

test("a GLOBAL goes before the tables, and the draft's preamble is kept", () => {
    const { text } = merge("# my notes\n\n" + TABLE, "GLOBAL late = b\n");
    assert.equal(text, "# my notes\n\nGLOBAL late = b\n\n" + TABLE);
});

test("the ANSWER goes after the tables, and the constraints before the objective", () => {
    const draft = TABLE + '\nCONSTRAINT One\n  MUSTBE 1 = 1\n\nOBJECTIVE Low\n  MINIMIZE 1\n';
    const { text } = merge(draft, 'CONSTRAINT Two\n  MUSTBE 2 = 2\n\nANSWER chores\n');
    assert.deepEqual(splitBlocks(text).blocks.map((b) => b.key),
                     ["TABLE chores", "ANSWER", "CONSTRAINT One", "CONSTRAINT Two", "OBJECTIVE"]);
});

test("the LLM is shown the ANSWER's tables only", () => {
    const table = (name) => ({ name, columns: ["A"], rows: [[1]] });
    const result = { status: "ok", answer: { status: "sat", objective: null, answer_tables: ["visit"],
                                             tables: [table("distance"), table("visit")] } };
    const text = resultText(result);
    assert.match(text, /TABLE visit/);
    assert.match(text, /Not shown: TABLE distance/);
    assert.doesNotMatch(text, /TABLE distance \(/);
});

test("only code with blocks is a model; unclosed fences count while streaming", () => {
    const { codes } = render("Here:\n```tablemate\n" + TABLE + "```\n\nand `x`:\n```\nswipl run\n```\n```\nOBJECTIVE Low\n  MINIMIZE 1");
    assert.deepEqual(codes.map(isModel), [true, false, true]);
});

test("a reply's proposal is the last version of each block, without what is accepted as it is", () => {
    const accepted = TABLE + '\nCONSTRAINT One\n  MUSTBE 1 = 1\n';
    const proposal = proposalOf(['CONSTRAINT Two\n  MUSTBE 2 = 2\n',
                                 TABLE + '  UNKNOWN Late IN 0..1\n\nCONSTRAINT One\n  MUSTBE 1 = 1\n\nCONSTRAINT Two\n  MUSTBE 4 = 4\n']);
    const { shown, blocks } = compare(accepted, proposal);
    assert.deepEqual(blocks.map((b) => [b.key, b.status]),
                     [["TABLE chores", "adds-columns"], ["CONSTRAINT Two", "new"]]);
    assert.deepEqual(blocks[0].columns, ["Late"]);
    assert.doesNotMatch(shown, /MUSTBE 2 = 2|CONSTRAINT One/);
    assert.equal(compare(accepted, 'CONSTRAINT One\n  MUSTBE 3 = 3\n').blocks[0].status, "changed");
    assert.equal(blockAt(accepted + '\nCONSTRAINT Two\n  MUSTBE x\n', 9), "CONSTRAINT Two");
});

test("the LLM gets what was new with each message: the request, the model, the last solve, and the test", () => {
    const thread = { messages: [
        { role: "user", content: "tables, please", request: "the problem", model: "" },
        { role: "assistant", content: "```tablemate\n" + TABLE + "```", test: { status: "ok", plans: "none", conflict: ["One a day."] } },
        { role: "user", content: "why?", run: { result: { status: "ok", answer: { status: "unsat", conflict: ["One a day."] } },
                                               verdict: { status: "ok", note: "Right: the request has no plan." } } },
        { role: "assistant", content: "Because.", test: { status: "ok" }, applied: true },
        { role: "user", content: "thanks" },
    ] };
    const out = llmMessages(thread, "LANG");
    assert.deepEqual(out.map((m) => m.role), ["system", "user", "assistant", "user", "assistant", "user"]);
    assert.match(out[0].content, /LANG/);
    assert.equal(out[1].content, "The request:\n> the problem\n\nThe editor is empty.\n\ntables, please");
    assert.match(out[3].content, /^The test of your proposal:\nThe proposal reads\.\nWith it, no plan meets every block\. These can't hold together:\n- One a day\./);
    assert.match(out[3].content, /I solved the model:\n\nNo plan\. These constraints cannot hold together:\n- One a day\.\n\nChecked against the correct answer: Right: the request has no plan\.\n\nwhy\?$/);
    assert.equal(out[5].content, "thanks");
});

test("the user's edits are told by block, ignoring comments and indentation", () => {
    const known = TABLE + '\nCONSTRAINT One\n  MUSTBE 1 = 1\n\nCONSTRAINT Two\n  MUSTBE 2 = 2\n';
    const edited = TABLE.replace("1..3", "1..4") + '\n# mine\nCONSTRAINT One\n    MUSTBE 1 = 1\n\nOBJECTIVE Low\n  MINIMIZE 1\n';
    assert.equal(describeChanges(changes(known, edited)), 'changed TABLE chores; added OBJECTIVE; removed CONSTRAINT Two');
    const out = llmMessages({ messages: [{ role: "user", content: "next", model: edited, edits: "changed TABLE chores" }] }, "L");
    assert.match(out[1].content, /^I edited the model myself: I changed TABLE chores\.\nThe model in the editor:/);
});

test("a CONSTRAINT's name says which block it is", () => {
    const text = TABLE + "\nCONSTRAINT Two_a_day  # at most\n  MUSTBE 1 = 1\n\nOBJECTIVE lowest\n  MINIMIZE 1\n";
    assert.deepEqual(blockInfoAt(text, 6), { key: "CONSTRAINT Two_a_day", kind: "CONSTRAINT", label: "Two_a_day" });
    assert.equal(blockInfoAt(text, 9).label, "lowest");
    const { text: merged, replaced, added } = merge(text, "CONSTRAINT Two_a_day\n  MUSTBE 2 = 2\n\nCONSTRAINT other\n  MUSTBE 3 = 3\n");
    assert.deepEqual([replaced, added], [["CONSTRAINT Two_a_day"], ["CONSTRAINT other"]]);
    assert.ok(!merged.includes("1 = 1") && merged.includes("2 = 2"));
});

test("the block at a line is what a test needs: its kind and name", () => {
    const text = TABLE + '\n# why\nCONSTRAINT One\n  MUSTBE 1 = 1\n';
    assert.deepEqual(blockInfoAt(text, 2), { key: "TABLE chores", kind: "TABLE", label: null });
    assert.deepEqual(blockInfoAt(text, 7), { key: "CONSTRAINT One", kind: "CONSTRAINT", label: "One" });
    assert.equal(blockInfoAt("# nothing yet\n", 1), null);
    // a comment just above a block is in it, as the shading and merging count it
    assert.equal(blockAt(text, 5), "CONSTRAINT One");
    assert.equal(blockAt(text, 4), "TABLE chores");
});

test("a proposal with a TABLE is the whole model: what it leaves out is removed, a block under a new name is renamed", () => {
    const model = TABLE + '\nCONSTRAINT One\n  MUSTBE 1 = 1\n\nCONSTRAINT Two\n  MUSTBE 2 = 2\n';
    const whole = compare(model, TABLE.replace("chores", "tasks") + '\nCONSTRAINT Uno\n  MUSTBE 1 = 1\n');
    assert.equal(whole.whole, true);
    assert.deepEqual(whole.blocks.map((b) => [b.key, b.status, b.from ?? null]),
                     [["TABLE tasks", "renamed", "TABLE chores"], ["CONSTRAINT Uno", "renamed", "CONSTRAINT One"],
                      ["CONSTRAINT Two", "removed", null]]);
    assert.doesNotMatch(applied(model, whole), /Two|chores/);
    const part = compare(model, 'CONSTRAINT Three\n  MUSTBE 3 = 3\n');
    assert.equal(part.whole, false);
    assert.match(applied(model, part), /One[^]*Two[^]*Three/);
});

test("a review shows each block a proposal changes, adds or removes, with the lines of the proposed text", () => {
    const original = 'TABLE t\n  KNOWN A IN (x, y)\n  UNKNOWN B IN 1..2\n\nCONSTRAINT one\n  MUSTBE t[A = x].B = 1\n\n' +
                     'CONSTRAINT two\n  MUSTBE t[A = y].B = 2\n\nCONSTRAINT three\n  MUSTBE t[A = y].B = 1\n\nOBJECTIVE Low\n  MINIMIZE SUM(t.B)\n';
    const whole = 'TABLE t\n  KNOWN A IN (x, y)\n  UNKNOWN B IN 1..2\n\n# renamed, and a comment\nCONSTRAINT uno\n  MUSTBE t[A = x].B = 1\n\n' +
                  'CONSTRAINT three\n  MUSTBE t[A = y].B = 2\n\nCONSTRAINT four\n  MUSTBE t[A = x].B >= 1\n';
    const proposed = applied(original, compare(original, proposalOf([whole])));
    assert.deepEqual(reviewChanges(original, proposed).map(({ status, key, from, last, old }) => [status, key, from, last, old]), [
        ["changed", "CONSTRAINT uno", 5, 7, 'CONSTRAINT one\n  MUSTBE t[A = x].B = 1'],
        // "two" was before "three": it goes back there; the removed come first at a line
        ["removed", "CONSTRAINT two", 9, 8, 'CONSTRAINT two\n  MUSTBE t[A = y].B = 2'],
        ["changed", "CONSTRAINT three", 9, 10, 'CONSTRAINT three\n  MUSTBE t[A = y].B = 1'],
        ["new", "CONSTRAINT four", 12, 13, null],
        // the objective was last: it goes back at the end
        ["removed", "OBJECTIVE", 15, 14, 'OBJECTIVE Low\n  MINIMIZE SUM(t.B)'],
    ]);
    // the same blocks, with other comments and indentation, change nothing
    assert.deepEqual(reviewChanges(original, original.replace('CONSTRAINT one', '# note\nCONSTRAINT one').replace("  MUSTBE t[A = y].B = 2", "    MUSTBE t[A = y].B = 2")), []);
});

test("a share link carries the model, its name and its example, and nothing else is taken for one", async () => {
    const model = "# Four chores.\n\nTABLE chores\n  KNOWN Chore IN (Laundry, Dishes)\n  UNKNOWN Day IN 1..3\n";
    const link = await shareLink("http://example.org/play/", { title: "Chores", model, source: { domain: "scheduling", id: "chores" } });
    assert.match(link, /^http:\/\/example\.org\/play\/#share=z[\w-]+$/);
    assert.deepEqual(await readShare(new URL(link).hash), { title: "Chores", model, source: { domain: "scheduling", id: "chores" } });
    assert.deepEqual((await readShare(new URL(await shareLink("http://x/", { title: "", model: "TABLE t" })).hash)),
                     { title: "Shared model", model: "TABLE t", source: null });
    for (const hash of ["#mxqqawyaagkuvl", "#share=", "#share=zAAAA", "#share=r" + btoa('{"m": 3}')]) assert.equal(await readShare(hash), null);
});

test("a SOLVE is a block, and with it the OBJECTIVEs are told apart by name", () => {
    const goal = (name, e = 1) => `\nOBJECTIVE ${name}\n  MINIMIZE ${e}\n`;
    const keys = (text) => splitBlocks(text).blocks.map((b) => b.key);
    // one goal: a proposal's takes its place, whatever its name
    assert.deepEqual(keys(merge(TABLE + goal("low"), goal("other", 2)).text), ["TABLE chores", "OBJECTIVE"]);
    // several, or a SOLVE in either text: by name
    const model = TABLE + goal("low") + goal("high") + "\nSOLVE low\n";
    assert.deepEqual(keys(model), ["TABLE chores", "OBJECTIVE low", "OBJECTIVE high", "SOLVE"]);
    const { text, replaced, added } = merge(model, goal("high", 2) + goal("third", 3) + "\nSOLVE high WITHOUT One\n");
    assert.deepEqual([replaced, added], [["OBJECTIVE high", "SOLVE"], ["OBJECTIVE third"]]);
    assert.deepEqual(keys(text), ["TABLE chores", "OBJECTIVE low", "OBJECTIVE high", "OBJECTIVE third", "SOLVE"]);
    assert.deepEqual(keys(merge(TABLE + goal("low"), goal("other") + "\nSOLVE other\n").text), ["TABLE chores", "OBJECTIVE low", "OBJECTIVE other", "SOLVE"]);
    assert.deepEqual(changes(model, model.replace("SOLVE low", "SOLVE high")).changed, ["SOLVE"]);
    assert.deepEqual(reviewChanges(TABLE + goal("low"), TABLE + goal("low") + goal("other") + "\nSOLVE other\n").map((c) => [c.status, c.key]),
                     [["new", "OBJECTIVE other"], ["new", "SOLVE"]]);
    assert.deepEqual(keys(proposalOf([goal("a"), goal("b", 2)])), ["OBJECTIVE"]);
    assert.ok(!tablesOnly(TABLE + "\nSOLVE\n"));
});

test("what a SOLVE leaves out is said, with a plan or without, and isn't tested", () => {
    const table = { name: null, columns: ["A"], unknown: ["A"], rows: [[1]] };
    const raw = { status: "ok", tables: [], objective_text: "low", left_out: ["early"], rules_out: null, answer: { status: "sat", objective: 1, tables: [table] } };
    assert.match(resultText(raw), /Objective \(low\): 1\n\nLeft out by the SOLVE: early\./);
    assert.match(resultText({ ...raw, answer: { status: "unsat", conflict: ["late"] } }), /- late\n\nLeft out by the SOLVE: early\./);
    const t = shapeTest(raw, [{ kind: "CONSTRAINT", label: "early" }]);
    assert.deepEqual([t.unused, t.rules_out], [["early"], undefined]);
    assert.match(testText(t), /Not solved for, as the SOLVE says: early\./);
    assert.deepEqual(shapeTest(raw, [{ kind: "OBJECTIVE", label: "high" }]).objective, undefined);
    assert.equal(shapeTest(raw, [{ kind: "OBJECTIVE", label: "low" }]).objective, 1);
    assert.equal(shapeTest(raw, [{ kind: "SOLVE", label: null }]).objective, 1);
});

test("a GLOBAL tested in the editor is looked at: what is still possible", () => {
    const block = blockInfoAt("TABLE t\nGLOBAL temp = t[Day = sun]\n", 2);
    assert.equal(block.name, "temp");
    assert.equal(viewedName([block]), "temp");
    assert.equal(viewedName([{ kind: "GLOBAL", label: null }]), null);          // the assistant's proposals
    const view = { name: "temp", kind: "value", above: ["a", "b"], possible: "0..2" };
    assert.deepEqual(shapeTest({ status: "ok", tables: [{ name: "t" }], view }, [block]), { status: "ok", view });
    const value = viewTable(view);
    assert.deepEqual([value.columns, value.rows], [["temp"], [["0..2"]]]);
    assert.match(value.notes[0], /above temp \(a, b\) still allow/);
    assert.match(viewTable({ ...view, possible: null }).notes[0], /can't hold together\. Move temp up/);
    const rows = { name: "temp", kind: "rows", table: "t", above: [], columns: ["Name", "Works"], unknown: ["Works"],
                   possible: [{ cells: ["Ann", "1"], in: "yes" }, { cells: ["Bob", "0..1"], in: "maybe" }, { cells: ["Cy", "0"], in: "no" }] };
    const table = viewTable(rows);
    assert.deepEqual([table.columns, table.rows], [["Name", "Works", "picked"], [["Ann", "1", "yes"], ["Bob", "0..1", "maybe"]]]);
    assert.deepEqual(viewTable({ ...rows, possible: rows.possible.slice(0, 1) }).columns, ["Name", "Works"]);
    assert.match(viewTable({ name: "d", kind: "data", above: [] }).notes[0], /data of a table/);
});

test("ranked goals are shown with their values, and each is solved for", () => {
    const table = { name: null, columns: ["A"], unknown: ["A"], rows: [[1]] };
    const raw = { status: "ok", tables: [], objective: true, objective_text: "low", goals: ["low", "even"], rules_out: null,
                  answer: { status: "sat", objective: 1, objectives: [1, 4], tables: [table] } };
    assert.match(resultText(raw), /\nObjective \(low\): 1\nObjective \(even\): 4$/);
    const t = shapeTest(raw, [{ kind: "OBJECTIVE", label: "even" }]);
    assert.equal(t.unused, undefined);
    assert.match(testText(t), /The best plan has low 1, then even 4\./);
    assert.deepEqual(shapeTest(raw, [{ kind: "OBJECTIVE", label: "third" }]).unused, ["third"]);
});

test("a test shows a table's rows with its chosen values as ?, and what a constraint rules out", () => {
    const raw = { status: "ok", tables: [], rules_out: false,
                  answer: { status: "sat", objective: null, tables: [{ name: null, columns: ["A", "B"], unknown: ["B"], rows: [["x", 1], ["y", 2]] }] } };
    const tables = shapeTest(raw, [{ kind: "TABLE", label: null }]);
    assert.deepEqual(tables.tables[0], { name: null, columns: ["A", "B"], unknown: ["B"], count: 2, sample: [["x", "?"], ["y", "?"]] });
    const c = shapeTest(raw, [{ kind: "CONSTRAINT", label: "x_early" }]);
    assert.deepEqual([c.plans, c.rules_out, c.tables], ["some", false, undefined]);
    const none = shapeTest({ ...raw, answer: { status: "unsat", conflict: ["x_late"] } }, [{ kind: "CONSTRAINT", label: "x_late" }]);
    assert.deepEqual([none.plans, none.conflict, none.rules_out], ["none", ["x_late"], undefined]);
    assert.deepEqual(shapeTest({ status: "error", error: "bad", line: 3 }, []), { status: "error", error: "bad", line: 3 });
});

test("a keyword in another case is marked where the keyword belongs, and is a name elsewhere", () => {
    assert.equal(mistyped("Constraint", true, ' a'), "CONSTRAINT");
    assert.equal(mistyped("Constraint", false, ""), null);              // a value Constraint, mid-line
    assert.equal(mistyped("in", false, " (a)"), "IN");
    assert.equal(mistyped("count", false, "(t)"), "COUNT");
    assert.equal(mistyped("Count", false, ") <= 2"), null);             // a column Count
    assert.equal(mistyped("abs", false, "(x.A)"), "ABS");
    assert.equal(mistyped("None", false, " of t.On"), null);
    assert.equal(mistyped("IN", false, " (a)"), null);
});

test("the LLM is told what a MAP is only when the user's model has one", () => {
    const told = (model) => llmMessages({ messages: [{ role: "user", content: "go", model }] }, "L")[0].content.includes(MAPS);
    assert.equal(told("TABLE t\n  KNOWN (A, B) IN MAP(1..2, (5, 6))"), true);
    assert.equal(told("TABLE t\n  KNOWN (A, B) IN ((1, 5), (2, 6))"), false);
});

test("a KNOWN line declares its columns, not the values in a MAP", () => {
    const vscode = createRequire(import.meta.url)("../tools/vscode-tablemate/extension.js");
    const text = "TABLE t\n  KNOWN (A, B, C) IN MAP((x, y), 1..2, ((1, 2), (3, _)))\n  UNKNOWN D IN 0..1\n";
    for (const names of [scan(text), vscode.scan(text)])
        assert.deepEqual(names.filter((r) => r.type === "column").map((r) => r.token.text), ["A", "B", "C", "D"]);
});

test("the editor marks declared names as the VS Code extension does, on every reference model", () => {
    const vscode = createRequire(import.meta.url)("../tools/vscode-tablemate/extension.js");
    const key = (r) => `${r.token.line}:${r.token.start}:${r.token.text}:${r.type}:${r.declaration}`;
    const root = new URL("../models/", import.meta.url);
    for (const domain of readdirSync(root))
        for (const file of readdirSync(new URL(`${domain}/`, root)).filter((f) => f.endsWith(".tm"))) {
            const text = readFileSync(new URL(`${domain}/${file}`, root), "utf8");
            assert.deepEqual(scan(text).map(key), vscode.scan(text).map(key), `${domain}/${file}`);
        }
});

test("the About window's LLM line says which LLM the assistant runs on, or why there is none", () => {
    assert.match(llmLine({ isStatic: true, models: [], model: "" }), /^N\/A .*local install/);
    assert.match(llmLine({ isStatic: false, models: [], model: "" }), /^N\/A .*Ollama/);
    assert.match(llmLine({ isStatic: false, models: ["gemma4:12b"], model: "" }), /^none chosen/);
    assert.match(llmLine({ isStatic: false, models: ["gemma4:12b"], model: "gemma4:12b" }), /^gemma4:12b /);
});

// The static build's solver, with a stand-in for its worker: "slow" models never answer.
test("the static build's solver stops on request, and later calls get a new worker", async () => {
    const workers = [];
    globalThis.Worker = class {
        constructor() {
            this.seen = [];
            workers.push(this);
            queueMicrotask(() => this.onmessage({ data: { id: 0, result: { ok: true } } }));
        }
        postMessage({ id, action, model }) {
            this.seen.push(`${action} ${model}`);
            if (model !== "slow") queueMicrotask(() => this.onmessage({ data: { id, result: { status: "ok", model } } }));
        }
        terminate() { this.terminated = true; }
    };
    const { solver } = await import("./static/api-wasm.mjs");
    const stopper = new AbortController();
    const solving = solver.solve("slow", stopper.signal);
    const checking = solver.check("next");                  // waits for the solve
    await new Promise((resolve) => setTimeout(resolve, 20));
    assert.deepEqual(workers.map((w) => w.seen), [["solve slow"]]);
    stopper.abort();
    await assert.rejects(solving, { name: "AbortError" });
    assert.equal((await checking).model, "next");
    assert.equal(workers[0].terminated, true);
    assert.deepEqual(workers[1].seen, ["check next"]);
    await assert.rejects(solver.solve("next", AbortSignal.abort()), { name: "AbortError" });
    assert.equal((await solver.solve("next", new AbortController().signal)).status, "ok");
    delete globalThis.Worker;
});

// MiniZinc's driver, with stand-ins for Prolog and MiniZinc: a text is the list of its constraints,
// and results says how a solve of it ends (a status, with a plan if it has one).
function minizincWith(results, constraints = ["a", "b", "c"], objective = true, goals = undefined) {
    const solved = [];
    const prolog = {
        async model(text, keep, goal) {
            return { status: "ok", constraints, objective, goals, minizinc: `${(keep ?? constraints.map((_, i) => i)).join("")}${goal ? " goal" : ""}${Array.isArray(goal) ? ` ${goal}` : ""}` };
        },
        async answer(text, found) { return { status: "ok", found }; },
    };
    class Model {
        addFile(name, text) { this.text = text; }
        solve() {
            solved.push(this.text);
            const [status, plan, goal] = results[this.text];
            let stop;
            const end = new Promise((resolve, reject) => {
                stop = () => reject(new Error("cancelled"));
                if (status !== "never") setTimeout(() => resolve({ status }), 1);
            });
            return { on: (_, f) => plan && f({ output: { json: { plan, goal } } }), then: end.then.bind(end), cancel: () => stop() };
        }
    }
    return { solved, solve: (signal, seconds) => solveWithMiniZinc("m", prolog, async () => ({ Model }), signal, seconds) };
}

test("MiniZinc's plan is an answer only when it is the best one, and goes back to Prolog", async () => {
    assert.deepEqual((await minizincWith({ "012 goal": ["OPTIMAL_SOLUTION", [1, 2]] }).solve()).found, { values: [1, 2] });
    assert.deepEqual((await minizincWith({ "012 goal": ["SATISFIED", [1, 2]] }).solve()).answer, { status: "timeout" });
    assert.deepEqual((await minizincWith({ "012 goal": ["SATISFIED", [3]] }, undefined, false).solve()).found, { values: [3] });
    assert.match((await minizincWith({ "012 goal": ["ERROR"] }).solve()).error, /ended with ERROR/);
});

test("with no plan, MiniZinc finds a minimal conflict, or a larger one if time runs out", async () => {
    const none = ["UNSATISFIABLE"], some = ["SATISFIED", [1]];
    const all = minizincWith({ "012 goal": none, 12: none, 2: some, 1: some });
    assert.deepEqual((await all.solve()).found, { conflict: [1, 2] });
    assert.deepEqual(all.solved, ["012 goal", "12", "2", "1"]);
    assert.deepEqual((await minizincWith({ "012 goal": none, 12: none, 2: ["UNKNOWN"] }).solve()).found, { conflict: [1, 2] });
});

test("ranked goals are solved in turn by MiniZinc, and all must be proven", async () => {
    const goals = ["low", "even", "late"];
    const first = { "012 goal": ["OPTIMAL_SOLUTION", [1], 5], "012 goal 5": ["OPTIMAL_SOLUTION", [2], 0] };
    const all = minizincWith({ ...first, "012 goal 5,0": ["OPTIMAL_SOLUTION", [3], 7] }, undefined, true, goals);
    assert.deepEqual((await all.solve()).found, { values: [3] });
    assert.deepEqual(all.solved, ["012 goal", "012 goal 5", "012 goal 5,0"]);
    const late = await minizincWith({ ...first, "012 goal 5,0": ["SATISFIED", [3], 7] }, undefined, true, goals).solve();
    assert.deepEqual(late.answer, { status: "timeout", settled: [5, 0] });
    assert.match(resultText(late), /no answer in time: the best low is 5, the best even is 0; the time ran out on late\./);
    assert.match((await minizincWith({ ...first, "012 goal 5": ["UNSATISFIABLE"] }, undefined, true, goals).solve()).error, /no plan has the best values/);
});

test("another plan as good from MiniZinc, none, out of time, or a worse one, which is an error", async () => {
    const another = (status, plan, objectives = [5]) => {
        class Model {
            addFile() {}
            solve() {
                const end = Promise.resolve({ status });
                return { on: (_, f) => plan && f({ output: { json: { plan } } }), then: end.then.bind(end), cancel() {} };
            }
        }
        const prolog = {
            model: async (text, keep, goal) => ({ status: "ok", minizinc: status && JSON.stringify(goal) }),
            answer: async (text, { values }) => ({ status: "ok", answer: { status: "sat", objectives, values } }),
        };
        return anotherWithMiniZinc("m", prolog, { best: [5], plans: [[1, 2]] }, async () => ({ Model }));
    };
    assert.deepEqual((await another("SATISFIED", [2, 1])).answer.values, [2, 1]);
    assert.deepEqual((await another("UNSATISFIABLE")).answer, { status: "none" });
    assert.deepEqual((await another(null)).answer, { status: "none" });            // clear without solving
    assert.deepEqual((await another("UNKNOWN")).answer, { status: "timeout" });
    assert.match((await another("SATISFIED", [2, 1], [4])).error, /isn't as good/);
});

test("MiniZinc stops on request", async () => {
    const stopper = new AbortController();
    const solving = minizincWith({ "012 goal": ["never"] }).solve(stopper.signal);
    setTimeout(() => stopper.abort(), 10);
    await assert.rejects(solving, { name: "AbortError" });
});

// The second look, with a stand-in for the assistant (its replies in turn) and for the solver.
async function looked(replies, reads = () => true) {
    const model = `# The request.\n\n${TABLE}\nCONSTRAINT One\n  MUSTBE 1 = 1\n`, said = [];
    const say = async (content, kind) => {
        said.push([kind, content]);
        const r = replies.shift();
        return typeof r === "string" ? { content: r } : r;
    };
    const test = async (text) => (reads(text) ? { status: "ok" } : { status: "error", error: "line 8: no such column" });
    return { ...(await secondLook(model, say, test)), said };
}
const fenced = (code) => `It misses one.\n\`\`\`\n${code}\`\`\``;

test("the second look keeps a model found right, or sent back as it was", async () => {
    const right = await looked(["RIGHT"]);
    assert.equal(right.outcome, "kept");
    assert.deepEqual(right.said, [["look", LOOK]]);
    assert.equal((await looked(["It looks fine to me."])).outcome, "kept");
    assert.equal((await looked([fenced(`${TABLE}\nCONSTRAINT One\n  MUSTBE 1 = 1\n`)])).outcome, "kept");
    assert.ok(saysRight("**RIGHT**.") && !saysRight("RIGHT, but the day is missing"));
});

test("rows that are copies of others are told as a fact, on the page and to the assistant", async () => {
    const t = { name: "bins", columns: ["Bin", "Capacity", "Used"], unknown: ["Used"], count: 25, copies: 20 };
    const plain = { ...t, name: "items", copies: 0 };
    const note = copiesText([plain, t]);
    assert.match(note, /^bins has 25 rows, and 20 are copies of others \(the same Bin and Capacity\)\. .*KNOWN \(Bin, Capacity\) IN \(\(value, value\), \.\.\.\)\.$/);
    assert.equal(copiesText([plain]), "");
    assert.equal(copiesText(undefined), "");
    assert.match(copiesText([{ ...t, name: null, count: 3, copies: 1 }]), /^The table has 3 rows, and 1 is a copy of another/);
    const answer = { status: "sat", objective: null, answer_tables: ["items"], tables: [{ ...t, rows: Array(25).fill([1, 100, 0]) }] };
    assert.ok(resultText({ status: "ok", tables: [plain, t], answer }).includes(note));
    const tested = shapeTest({ status: "ok", tables: [t], rules_out: null, answer }, [{ kind: "TABLE", label: null }]);
    assert.ok(testText(tested).includes(note));
    assert.ok(testText(shapeTest({ status: "ok", tables: [t], answer: { status: "unsat", conflict: [] } }, [{ kind: "TABLE", label: null }])).includes(note));
    const said = [];
    await secondLook("TABLE t\n  KNOWN A IN 1..2\n", async (m) => { said.push(m); return { content: "RIGHT" }; }, null, null, note);
    assert.deepEqual(said, [`${note}\n\n${LOOK}`]);
});

test("a tuple written twice, a column that nothing limits, and a goal at 0 or below are told as facts", () => {
    const t = { name: "pairs", columns: ["A", "B", "X"], unknown: ["X"], count: 4, copies: 2, repeated: [{ columns: ["A", "B"], values: [[1, 2], [3, 3]] }] };
    const note = copiesText([t]);
    assert.match(note, /^pairs has 4 rows, and 2 are copies of others\. Written more than once in the list of \(A, B\): \(1, 2\), \(3, 3\)\./);
    assert.doesNotMatch(note, /as tuples/);
    assert.match(copiesText([{ ...t, repeated: [{ columns: ["A", "B"], values: Array(10).fill([1, 2]) }] }]), /, and 2 more\./);
    assert.match(unlimitedText(["t.X"]), /limits t\.X, or depends on it:/);
    assert.equal(unlimitedText(undefined), "");
    const answer = { status: "sat", objective: 0, objectives: [0, -3, 5], unlimited: ["pairs.X"], answer_tables: null, tables: [{ ...t, rows: Array(4).fill([1, 2, 0]) }] };
    const raw = { status: "ok", tables: [t], goals: ["cost", "waste", "gain"], objective_text: "cost", rules_out: null, answer };
    const tested = shapeTest(raw, [{ kind: "TABLE", label: "pairs" }]);
    assert.equal(factsText(tested), [note, unlimitedText(["pairs.X"]), "In the best plan, cost is 0.", "In the best plan, waste is -3, below zero."].join("\n"));
    assert.ok(testText(tested).includes(unlimitedText(["pairs.X"])));
    assert.ok(resultText(raw).includes(unlimitedText(["pairs.X"])));
    assert.equal(factsText(shapeTest({ ...raw, goals: ["gain"], tables: [], answer: { ...answer, tables: [], objectives: [5], unlimited: [] } }, [])), "");
    assert.equal(factsText(shapeTest({ ...raw, tables: [], answer: { status: "timeout", unlimited: ["pairs.X"] } }, [])), unlimitedText(["pairs.X"]));
});

test("a part of a goal that no choice can change is told as a fact", () => {
    const parts = [{ goal: "cost", aggregate: "SUM", tables: ["jobs"], value: 60 }, { goal: "cost", aggregate: "MAX", tables: [], value: 3 }];
    const note = fixedText(parts);
    assert.match(note, /^Part of the goal cost, its SUM over jobs, is 60 whatever the solver chooses: .*\nPart of the goal cost, its MAX of known values, is 3 /);
    assert.match(fixedText([{ ...parts[0], tables: ["a", "b"] }]), /its SUM over a and b, is/);
    assert.equal(fixedText(undefined), "");
    const raw = { status: "ok", tables: [], goals: ["cost"], objective_text: "cost", rules_out: null, fixed_parts: parts,
        answer: { status: "sat", objective: 65, objectives: [65], unlimited: [], answer_tables: null, tables: [] } };
    const tested = shapeTest(raw, [{ kind: "OBJECTIVE", label: "cost" }]);
    assert.equal(factsText(tested), note);
    assert.ok(testText(tested).includes(note));
    assert.ok(resultText(raw).includes(note));
    assert.ok(resultText({ ...raw, answer: undefined }).includes(note));
    assert.equal(factsText(shapeTest({ ...raw, fixed_parts: [] }, [])), "");
});

test("the second look gives the corrected model, with the request, whole or a few blocks", async () => {
    const whole = await looked([fenced(`${TABLE}\nCONSTRAINT Two\n  MUSTBE 2 = 2\n`)]);
    assert.equal(whole.outcome, "corrected");
    assert.match(whole.text, /^# The request\.\n[^]*CONSTRAINT Two/);
    assert.doesNotMatch(whole.text, /CONSTRAINT One/);
    const part = await looked([fenced('CONSTRAINT Two\n  MUSTBE 2 = 2\n')]);
    assert.match(part.text, /TABLE chores[^]*CONSTRAINT One[^]*CONSTRAINT Two/);
});

test("a correction that does not read gets its errors, twice; then the model stays", async () => {
    const bad = fenced(`${TABLE}\nCONSTRAINT Bad\n  MUSTBE x\n`), good = fenced(`${TABLE}\nCONSTRAINT Good\n  MUSTBE 2 = 2\n`);
    const reads = (text) => !text.includes("Bad");
    const fixed = await looked([bad, good], reads);
    assert.equal(fixed.outcome, "corrected");
    assert.equal(fixed.said[1][0], "fix");
    assert.match(fixed.said[1][1], /^Reading your model failed:\n\nin CONSTRAINT Bad: no such column/);
    const never = await looked([bad, bad, bad, good], reads);
    assert.deepEqual([never.outcome, never.said.length], ["unread", 3]);
    assert.equal((await looked([{ content: fenced(TABLE), stopped: true }])).outcome, "stopped");
    assert.match(unread("no table", ""), /no table/);
});

test("only what the assistant proposes is corrected, and it is told", async () => {
    const model = `${TABLE}\nCONSTRAINT mine\n  MUSTBE 1 == 1\n`;
    const proposed = `${model}\nCONSTRAINT new\n  FOREACH a IN x\n    FOREACH b IN y\n  MUSTBE a = b\n`;
    const fixed = proposed.replace("x\n    FOREACH b", "x,\n    b");
    const { text, lines } = corrections(model, proposed, fixed);
    assert.equal(text, fixed);
    assert.deepEqual(lines, [{ line: proposed.split("\n").findIndex((l) => l.includes("a IN x")) + 1,
                               old: "FOREACH a IN x\n  FOREACH b IN y", new: "FOREACH a IN x,\n  b IN y" }]);
    assert.equal(corrections(model, proposed, fixed.replace("==", "=")), null);        // the user's own block
    assert.equal(corrections(model, proposed, undefined), null);
    assert.deepEqual(lineChanges("a\nb\nc", "a\nB\nB2\nc\nd"), [{ line: 2, old: "b", new: "B\nB2" }, { line: 4, old: "", new: "d" }]);
    // told with the next message, also if the proposal was kept; and in the messages that the page sends
    const told = llmMessages({ messages: [{ role: "user", content: "go" }, { role: "assistant", content: "...", proposal: {}, corrections: lines, applied: true },
                                          { role: "user", content: "next" }] }, "L").at(-1).content;
    assert.match(told, /corrected[^]*FOREACH a IN x\n {6}FOREACH b IN y\nis now\n {4}FOREACH a IN x,\n {6}b IN y\n\nnext$/);
    const said = [], good = `${TABLE}\nCONSTRAINT Good\n  MUSTBE 2 = 2\n`;
    const look = await secondLook(TABLE, async (content) => { said.push(content); return { content: fenced(good.replace("2 = 2", "2 == 2")) }; },
                                  async (t) => ({ status: "ok", text: t.replace("==", "="), corrections: [{ line: 1, old: "==", new: "=" }] }), lines);
    assert.ok(said[0].startsWith("Some lines you wrote") && said[0].endsWith(LOOK));
    assert.ok(look.text.includes("2 = 2") && look.corrections.length === 1);
});

test("the LLM gets the second look as it is, and later the test of the proposal that stays", () => {
    const thread = { messages: [
        { role: "user", content: "write it" },
        { role: "assistant", content: "model", proposal: {}, test: { status: "ok", plans: "some" } },
        { role: "user", content: LOOK, auto: "look" },
        { role: "assistant", content: "RIGHT" },
        { role: "user", content: "why?" },
    ] };
    const out = llmMessages(thread, "L");
    assert.equal(out[3].content, LOOK);
    assert.equal(out[5].content, "The test of your proposal:\nThe proposal reads.\n\nwhy?");
    thread.messages[1].applied = true;
    assert.equal(llmMessages(thread, "L")[5].content, "why?");
});

test("the tables come first: only tables are proposed, and then the rest is asked for", () => {
    const rest = 'CONSTRAINT One\n  MUSTBE 1 = 1\n\nOBJECTIVE Low\n  MINIMIZE 1\n';
    assert.equal(tablesOf([`GLOBAL late = b\n\n${TABLE}\n${rest}`]), "GLOBAL late = b\n\n" + TABLE);
    assert.ok(tablesOnly("# The request.\n\n" + TABLE));
    assert.ok(!tablesOnly("# The request.\n") && !tablesOnly(TABLE + "\n" + rest));

    const asked = [{ role: "user", content: STEPS.tables.shown, step: "tables" }, { role: "assistant", content: "tables" }];
    assert.ok(deciding(asked, "# The request.\n") && deciding(asked, TABLE));
    assert.ok(!deciding(asked, TABLE + "\n" + rest) && !deciding([], TABLE));
    assert.ok(!deciding([...asked, { role: "user", step: "model" }], TABLE));

    const out = llmMessages({ messages: [...asked, { role: "user", content: "a row per day", deciding: true },
                                         { role: "assistant", content: "tables 2" },
                                         { role: "user", content: STEPS.model.shown, step: "model" }] }, "L").map((m) => m.content);
    assert.deepEqual(out.slice(1), [STEPS.tables.told, "tables", `a row per day\n\n${DECIDING}`, "tables 2", STEPS.model.told]);
});

test("the assistant says what it understands, in words, before any model", () => {
    const text = "# The request.\n";
    const asked = [{ role: "user", content: UNDERSTAND.shown, step: "understand", asked: "The request.", model: text }, { role: "assistant", content: "OPEN POINTS" }];
    assert.ok(understanding(asked, text) && !understanding(asked, TABLE) && !understanding([], text));
    assert.ok(!understanding([...asked, { role: "user", step: "tables" }], text) && !deciding(asked, text));
    const talk = [...asked, { role: "user", content: "once each" }, { role: "assistant", content: "again" }, { role: "user", content: "and now?", asked: "Another." }];
    const out = understandingMessages([{ role: "user", content: "before" }, ...talk]);
    assert.deepEqual(out.map((m) => m.role), ["user", "assistant", "user", "assistant", "user"]);
    assert.ok(out[0].content.startsWith("You turn a request into a paper") && out[0].content.endsWith("Request:\n\nThe request."));
    assert.ok(!/tablemate|\\`/.test(out[0].content));
    assert.equal(out[2].content, `once each\n\n${TALKING}`);
    assert.equal(out[4].content, `The request is now:\n\nAnother.\n\nand now?\n\n${TALKING}`);
    // then the tables: what was said is there, the guide to the text isn't
    const next = llmMessages({ messages: [...talk.slice(0, 4), { role: "user", content: STEPS.tables.shown, step: "tables" }] }, "L").map((m) => m.content);
    assert.ok(next[1].includes("# The request.") && next[1].endsWith(UNDERSTAND.told));
    assert.deepEqual(next.slice(2), ["OPEN POINTS", "once each", "again", STEPS.tables.told]);
});

// Several models: attempts with a goal's value, no plan ("none"), a plan without a goal ("plan"), a time-out or a failure.
const tried = (...answers) => answers.map((v) => {
    if (v === "failed") return { failed: "line 3: no" };
    const answer = v === "none" ? { status: "unsat", conflict: ["c"] } : v === "timeout" ? { status: "timeout" }
        : v === "plan" ? { status: "sat", objective: null, objectives: [], tables: [] } : { status: "sat", objective: v, objectives: [v], tables: [] };
    return { model: "TABLE t", result: { status: "ok", tables: [], constraints: [], goals: v === "plan" ? [] : ["cost"], answer } };
});
const fence = (code) => `So:\n\`\`\`\n${code}\n\`\`\``;

test("attempts are grouped by answer, the most common first, then the one that came first", () => {
    const a = tried(12, 6, "failed", 6, "none", "timeout");
    assert.deepEqual(tally(a).map((g) => g.attempts), [[1, 3], [0], [4]]);
    assert.deepEqual(a.map(answerText), ["cost 12", "cost 6", "didn't run", "cost 6", "no plan", "no answer in time"]);
    assert.equal(answerOf(a[2]), null);
    assert.notEqual(answerOf(tried("plan")[0]), answerOf(tried(0)[0]));
    assert.match(factsOf(tried(-92)[0]), /cost is -92, below zero/);
    assert.equal(factsOf(tried("failed")[0]), "");
});

test("what the attempts say together: how many agree, never that they are right", () => {
    const says = (...answers) => verdictOf(tried(...answers));
    assert.equal(says(6, 6, 6), "3 of 3 models agree.");
    assert.match(says(6, 5, 6, 6), /^3 of 4 models agree, and others don't\./);
    assert.match(says(6, 6, 5, 4, "failed"), /^The models disagree\./);
    assert.match(says(6, "failed", "timeout"), /^Only one of 3 models gave an answer/);
    assert.match(says(6), /^Only one model/);
    assert.match(says("plan", "plan", "plan"), /^3 of 3 models have a plan, but no goal/);
    assert.equal(says("none", "none", "none"), "3 of 3 models agree.");
    assert.equal(says("failed", "failed"), "None of 2 models gave an answer.");
    assert.equal(says(), "Stopped before the first model.");
});

test("an attempt is the tables, the model, and its errors, in a conversation of its own", async () => {
    const said = [], states = [], replies = [fence("TABLE t"), fence("TABLE t # bad"), "Sorry.", fence("TABLE t # slip")];
    const out = await attempt("LANGUAGE", "Pack them.", {
        say: async (messages) => { said.push(messages.map((m) => m.content)); return { content: replies.shift() }; },
        check: async (text) => (/bad/.test(text) ? { status: "error", error: "line 1: bad" } : /slip/.test(text) ? { status: "error", error: "slip", corrected: "TABLE t # fixed\n" } : { status: "ok" }),
        solve: async () => ({ status: "ok", prolog: "p", answer: { status: "unsat" } }),
        on: (s) => states.push(s),
    });
    assert.deepEqual(out, { model: "TABLE t # fixed", result: { status: "ok", answer: { status: "unsat" } } });
    assert.deepEqual(states, ["tables", "model", "solving", "fixing", "fixing", "solving"]);
    assert.equal(said[0][0], asked("LANGUAGE", "Pack them."));
    assert.deepEqual([said[1].length, said[1][2]], [3, STEPS.model.told]);
    assert.match(said[2].at(-1), /^Reading your model failed:\n\nline 1: bad\n/);
    assert.match(said[3].at(-1), /^I found no code block/);
});

test("an attempt that never runs says why; one whose solver fails is sent the error", async () => {
    const say = async () => ({ content: fence("TABLE t") });
    const out = await attempt("L", "R", { say, check: async () => ({ status: "ok" }), solve: async () => ({ status: "error", error: "line 2: no row" }) });
    assert.deepEqual(out, { failed: "line 2: no row", model: "TABLE t" });
    assert.deepEqual(await attempt("L", "R", { say: async () => ({ content: "No." }) }), { failed: "it wrote no model" });
});

// A vote whose attempts give these values in turn; "stop" is a reply that the user stopped.
async function voted(...values) {
    const attempts = [], calls = {
        say: async () => (values[0] === "stop" ? { content: "", stopped: true } : values[0] === "down" ? { content: "", error: "no LLM" } : { content: fence("TABLE t") }),
        check: async () => ({ status: "ok" }),
        solve: async () => {
            const v = values.shift();
            if (v === "abort") throw Object.assign(new Error("x"), { name: "AbortError" });
            return tried(v)[0].result ?? { status: "error", error: "no" };
        },
    };
    return { ...(await vote(attempts, "L", "R", calls)), answers: attempts.map(answerText), attempts };
}

test("a vote ends when three agree, or after five; stopped, it keeps the attempts that ended", async () => {
    assert.deepEqual((await voted(6, 6, 6, 7)).answers, ["cost 6", "cost 6", "cost 6"]);
    assert.deepEqual((await voted(6, 5, 6, 6, 9)).answers.length, 4);
    assert.equal((await voted(1, 2, 3, 4, 5, 6)).answers.length, 5);
    const stopped = await voted(6, 5, "stop");
    assert.deepEqual([stopped.stopped, stopped.answers.length], [true, 2]);
    assert.deepEqual([(await voted(6, "abort")).stopped, (await voted(6, "abort")).answers.length], [true, 1]);
    assert.deepEqual([(await voted("down")).error, (await voted("down")).answers.length], ["no LLM", 0]);
    assert.ok((await voted(6, 6, 6)).attempts.every((a) => !("state" in a)));
});

test("the assistant doesn't see a vote, and sees the model used as its own", () => {
    const messages = [{ role: "vote", attempts: tried(6, 6, 6) }, { role: "user", content: "Write it.", shown: "Use the model with cost 6." }, { role: "assistant", content: fence("TABLE t") }];
    assert.deepEqual(llmMessages({ messages }, "L").slice(1).map((m) => m.content), ["Write it.", fence("TABLE t")]);
});

test("a plan's table as a grid", () => {
    const pairs = (as, bs) => as.flatMap((a) => bs.map((b) => [a, b]));
    // 0..1: names down, numbers across, whatever their order in the table; a missing row is null
    const works = { columns: ["Shift", "Guard", "Works"], unknown: ["Works"], rows: [[10, "gil", 1], [10, "hal", 0], [2, "gil", 0]] };
    assert.deepEqual(gridsOf(works), [{ title: "Works", corner: "Guard \\ Shift", across: [2, 10], groupedBy: null, groups: [],
        lines: [{ head: "gil", cells: [false, true] }, { head: "hal", cells: [null, false] }] }]);
    // other values are written; a cost that the pair decides is no key; each chosen column has its grid
    const start = { columns: ["Job", "Machine", "Cost", "Start", "Late"], unknown: ["Start", "Late"], rows: pairs(["a", "b"], ["x", "y"]).map(([j, m], i) => [j, m, 5, i * 3, i % 2]) };
    assert.deepEqual(gridsOf(start).map((g) => g.title), ["Start", "Late"]);
    assert.deepEqual(gridsOf(start)[0].lines, [{ head: "a", cells: [[0], [3]] }, { head: "b", cells: [[6], [9]] }]);
    // three known columns with a 0..1: the one that is alone in each cell goes inside, here the machine
    const rota = { columns: ["Shift", "Operator", "Machine", "Works"], unknown: ["Works"],
        rows: [0, 1].flatMap((s) => pairs(["u1", "u2"], ["m1", "m2"]).map(([o, m]) => [s, o, m, Number(o === "u1" && m === (s ? "m2" : "m1"))])) };
    const [g] = gridsOf(rota);
    assert.equal(g.title, "Machine where Works is 1");
    assert.deepEqual([g.across, g.lines], [[0, 1], [{ head: "u1", cells: [["m1"], ["m2"]] }, { head: "u2", cells: [[], []] }]]);
    // no grid: one known column, nothing chosen, copied rows, three known columns and a number, no rows
    for (const t of [{ columns: ["A", "X"], unknown: ["X"], rows: [[1, 1], [2, 0]] }, { columns: ["A", "B"], unknown: [], rows: [[1, 1], [1, 2]] },
                     { ...works, rows: [...works.rows, works.rows[0]] }, { ...rota, rows: rota.rows.map((r) => [...r.slice(0, 3), 7]) }, { ...works, rows: [] }])
        assert.deepEqual(gridsOf(t), []);
});

test("a table as text, and how long a run took", () => {
    assert.equal(linedUp([["Guard", "1", "10"], ["Zoë", "x", "."], ["gil", ".", ""]]), "Guard  1  10\nZoë    x  .\ngil    .");
    assert.deepEqual([0, 598, 31598, 60000, 65020].map(durationText), ["0ms", "598ms", "31s 598ms", "1m 0s 0ms", "1m 5s 20ms"]);
});

test("a grid's columns grouped by a column that goes with them", () => {
    const shifts = [[0, 1, 0], [1, 1, 8], [2, 2, 0], [3, 2, 8]];
    const t = { columns: ["Shift", "Day", "Hour", "Operator", "Machine", "Works"], unknown: ["Works"],
        rows: shifts.flatMap((s) => [["u1", "m1"], ["u1", "m2"], ["u2", "m2"]].map(([o, m]) => [...s, o, m, Number(o === "u1" ? m === (s[0] % 2 ? "m2" : "m1") : s[0] === 2)])) };
    const [g] = gridsOf(t);
    assert.deepEqual([g.corner, g.groupedBy, g.groups, g.across], ["Operator \\ Hour", "Day", [{ head: 1, span: 2 }, { head: 2, span: 2 }], [0, 8, 0, 8]]);
    assert.equal(gridText(g), "Machine where Works is 1 (Operator \\ Hour)\n\nDay 1  0   8\nu1     m1  m2\nu2     .   .\n\nDay 2  0   8\nu1     m1  m2\nu2     m2  .");
    assert.match(rowsText(t), /^Shift  Day  Hour  Operator  Machine  Works\n0      1    0     u1        m1       1\n/);
    // without the hour, the shifts keep their numbers
    const noHour = { ...t, columns: t.columns.filter((c) => c !== "Hour"), rows: t.rows.map((r) => r.filter((_, i) => i !== 2)) };
    assert.deepEqual([gridsOf(noHour)[0].corner, gridsOf(noHour)[0].across], ["Operator \\ Shift", [0, 1, 2, 3]]);
    // no groups: days that aren't side by side, or a day with one shift only
    for (const days of [[1, 2, 1, 2], [1, 1, 1, 2], [1, 1, 1, 1]])
        assert.deepEqual(gridsOf({ ...noHour, rows: noHour.rows.map((r) => [r[0], days[r[0]], ...r.slice(2)]) })[0].groups, []);
    const plain = { columns: ["A", "B", "X"], unknown: ["X"], rows: [["p", 1, 1], ["p", 2, 0], ["q", 1, 0]] };
    assert.equal(gridText(gridsOf(plain)[0]), "X\nA \\ B  1  2\np      x  .\nq      .  -");
});
