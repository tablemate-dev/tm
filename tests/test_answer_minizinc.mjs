// The command line of the MiniZinc back end: node --test tests/test_answer_minizinc.mjs
// The solves need swipl and the minizinc package (npm install --prefix web), and are skipped without it.
import test from "node:test";
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { existsSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { answerText } from "../src/answer_minizinc.mjs";

const at = (path) => fileURLToPath(new URL(path, import.meta.url));
const skip = !existsSync(at("../web/node_modules/minizinc/dist/minizinc.wasm")) && "the minizinc package is not installed";
const run = (...args) => spawnSync("node", [at("../src/answer_minizinc.mjs"), ...args], { encoding: "utf8", timeout: 60000 });

function withModel(text, f) {
    const folder = mkdtempSync(join(tmpdir(), "tm-"));
    try {
        const file = join(folder, "m.tm");
        writeFileSync(file, text);
        return f(file);
    } finally {
        rmSync(folder, { recursive: true });
    }
}

const TABLE = "TABLE t\n  KNOWN (A, W) IN ((x, 3), (y, 4), (z, 5))\n  UNKNOWN B IN 0..1\n";

test("an answer is printed as src/answer.pl prints it", () => {
    const table = (name) => ({ name, columns: ["A", "L", "B"], unknown: ["B"], rows: [["x", [1, 2], 0]] });
    assert.equal(answerText({ status: "ok", objective_text: "low", answer: { status: "sat", objective: 0, tables: [table("t")] } }),
                 "  [t,x,[1,2],0]\nobjective (low): 0");
    assert.equal(answerText({ status: "ok", objective_text: null, answer: { status: "sat", objective: null, tables: [table(null)] } }), "  [x,[1,2],0]");
    assert.equal(answerText({ status: "ok", answer: { status: "timeout" } }), "No answer in time.");
    assert.equal(answerText({ status: "ok", goals: ["low", "even"], answer: { status: "timeout", settled: [3] } }),
                 "No answer in time: the best low is 3; the time ran out on even.");
    assert.equal(answerText({ status: "ok", answer: { status: "unsat", conflict: ["a", "b"] } }),
                 "No plan. These constraints cannot hold together:\n  a\n  b");
});

test("a wrong call says how to use it", () => {
    for (const args of [[], ["m.pl"], ["--seconds", "x", "m.tm"], ["--fast", "m.tm"]]) {
        const { status, stderr } = run(...args);
        assert.equal(status, 2);
        assert.match(stderr, /usage: node/);
    }
});

test("the best plan, as text and as JSON", { skip }, () => {
    withModel(`${TABLE}CONSTRAINT weight\n  MUSTBE SUM(t.W * t.B) <= 8\nOBJECTIVE most\n  MAXIMIZE SUM(t.W * t.B)\n`, (file) => {
        const text = run(file);
        assert.deepEqual([text.status, text.stdout], [0, `${file}\n  [x,3,1]\n  [y,4,0]\n  [z,5,1]\nobjective (most): 8\n`]);
        const json = JSON.parse(run("--json", file).stdout);
        assert.deepEqual([json.file, json.status, json.answer.objective, json.answer.values], [file, "ok", 8, [1, 0, 1]]);
    });
});

test("the goal and the constraints a SOLVE chooses", { skip }, () => {
    withModel(`${TABLE}CONSTRAINT weight\n  MUSTBE SUM(t.W * t.B) <= 8\nCONSTRAINT all\n  MUSTBE SUM(t.B) = 3\n`
        + `OBJECTIVE most\n  MAXIMIZE SUM(t.W * t.B)\nOBJECTIVE least\n  MINIMIZE SUM(t.W * t.B)\nSOLVE most WITHOUT all\n`,
              (file) => assert.match(run(file).stdout, /objective \(most\): 8\nleft out: all\n$/));
});

test("a remainder goes from 0 up, also of a negative number and in a condition", { skip }, () => {
    const model = (table, goal) => `TABLE t\n  KNOWN I IN 1..3\n  UNKNOWN A IN -4..${table}\nCONSTRAINT c\n  FOREACH r IN t\n`
        + `  MUSTBE r.A % 3 = 2\n  MUSTBE r.A < -2 WHENEVER NOT (r.A % 2 = 1)\nOBJECTIVE o\n  ${goal} SUM(t.A)\n`;
    withModel(model(4, "MAXIMIZE"), (file) => assert.match(run(file).stdout, /objective \(o\): -3\n/));     // -1, not 2
    withModel(model(-2, "MINIMIZE"), (file) => assert.match(run(file).stdout, /objective \(o\): -12\n/));   // -4
});

test("a quotient is rounded down, and a power is a product, as in CLP(FD)", { skip }, () => {
    const floor = (a, m) => Math.floor(a / m), as = [-7, -6, -1, 0, 5, 9];
    const rows = as.map((a, i) => `(${i + 1}, ${a})`).join(", ");
    withModel(`TABLE t\n  KNOWN (I, K) IN (${rows})\n  UNKNOWN A IN -9..9\n  UNKNOWN Q IN -99..99\n  UNKNOWN R IN -99..99\n  UNKNOWN C IN -999..999\nCONSTRAINT c\n  FOREACH r IN t\n`
        + `  MUSTBE r.A = r.K\n  MUSTBE r.Q = r.A // 3\n  MUSTBE r.R = (r.A + 1) // 4\n  MUSTBE r.C = r.A ^ 3\n`,
              (file) => { const out = run(file).stdout; as.forEach((a, i) => assert.ok(out.includes(`[${i + 1},${a},${a},${floor(a, 3)},${floor(a + 1, 4)},${a ** 3}]`), out)); });
});

test("a number times itself, which CLP(FD) writes as a square", { skip }, () => {
    withModel(`TABLE t\n  KNOWN I IN 1..2\n  UNKNOWN A IN -5..5\nCONSTRAINT c\n  MUSTBE SUM(t.A) = 3\nOBJECTIVE o\n`
        + `  LOCAL a = t[I = 1].A - 4\n  LOCAL b = t[I = 2].A\n  MINIMIZE a * a + b * b\n`,
              (file) => assert.match(run(file).stdout, /objective \(o\): 1\n/));
});

test("a minimal conflict, and an error with its status", { skip }, () => {
    withModel(`${TABLE}CONSTRAINT all\n  MUSTBE SUM(t.B) = 3\nCONSTRAINT x_free\n  MUSTBE t[A = x].B <= 1\nCONSTRAINT light\n  MUSTBE SUM(t.W * t.B) <= 11\n`, (file) => {
        const { status, stdout } = run(file);
        assert.deepEqual([status, stdout], [0, `${file}\nNo plan. These constraints cannot hold together:\n  all\n  light\n`]);
    });
    withModel("TABLE t\n  KNOWN A IN (x)\n  UNKNOWN B\n", (file) => {
        const { status, stderr } = run(file);
        assert.equal(status, 1);
        assert.match(stderr, /m\.tm: line 3: /);
    });
});

test("ranked goals, each among the best plans for those before it", { skip }, () => {
    const goals = "CONSTRAINT two\n  MUSTBE SUM(t.B) = 2\nOBJECTIVE few\n  MINIMIZE SUM(t.B)\nOBJECTIVE heavy\n  MAXIMIZE SUM(t.W * t.B)\n"
        + "OBJECTIVE no_z\n  MINIMIZE t[A = z].B\n";
    const objectives = (ranked) => withModel(`${TABLE}${goals}SOLVE ${ranked}\n`, (file) => run(file).stdout.match(/objective.*/g));
    assert.deepEqual(objectives("few THEN heavy THEN no_z"), ["objective (few): 2", "objective (heavy): 9", "objective (no_z): 1"]);
    assert.deepEqual(objectives("no_z THEN heavy"), ["objective (no_z): 0", "objective (heavy): 7"]);
});
