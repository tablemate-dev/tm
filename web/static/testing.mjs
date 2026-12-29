// The test of a proposal, or of a block of the editor, from src/service.pl's test_model/3 (raw):
// what the page shows and the assistant is told. Pure: no DOM; shared by both builds (api.mjs).
//
//   level 1   whether the model reads (else the error)
//   level 2   by kind of block:
//             tables      their rows: how many, a few, and which columns are chosen
//             constraint  whether a plan still meets every block; if so, whether this one rules
//                         out any plan the other blocks allow (if not, it adds nothing as written)
//             helper      whether a plan still meets every block
//             objective   the best plan and its value
//             any the SOLVE leaves out: that it does, and no more
//
// "No plan" is reported as a fact, with the requirements that can't hold together: some requests
// have no plan.

import { objectivesOf } from "./prompts.mjs";

export const SAMPLE = 4;

// The constraints whose effect is tested: those of blocks ({kind, label}).
export function testedLabels(blocks) {
    return blocks.filter((b) => b.kind === "CONSTRAINT" && b.label).map((b) => b.label);
}

export function shapeTest(raw, blocks) {
    if (raw.status !== "ok") return { status: "error", error: raw.error, line: raw.line ?? null };
    const kinds = new Set(blocks.map((b) => b.kind));
    const answer = raw.answer;
    const out = { status: "ok", plans: { sat: "some", unsat: "none" }[answer.status] ?? "unknown" };
    if (answer.status === "unsat") out.conflict = answer.conflict || [];
    if (["TABLE", "GLOBAL", "ANSWER"].some((k) => kinds.has(k)))
        out.tables = answer.tables?.length ? answer.tables.map(tableSummary)
            : raw.tables.map(({ name, columns, unknown, count, copies, repeated }) => ({ name, columns, unknown, ...(copies ? { count, copies, repeated } : {}) }));
    if (answer.unlimited?.length) out.unlimited = answer.unlimited;
    if (raw.fixed_parts?.length) out.fixed_parts = raw.fixed_parts;
    const low = answer.status === "sat" ? objectivesOf(raw).filter((o) => o.value <= 0) : [];
    if (low.length) out.low_goals = low;
    const solvedFor = (b) => (b.kind === "CONSTRAINT" ? !raw.left_out?.includes(b.label)
        : b.kind !== "OBJECTIVE" || !raw.objective_text || (raw.goals ?? [raw.objective_text]).includes(b.label));
    const unused = blocks.filter((b) => b.label && !solvedFor(b)).map((b) => b.label);
    if (unused.length) out.unused = unused;
    blocks = blocks.filter(solvedFor);
    if (blocks.some((b) => b.kind === "OBJECTIVE" || b.kind === "SOLVE") && answer.status === "sat") {
        out.objective = answer.objective;
        if (raw.goals?.length > 1) out.objectives = objectivesOf(raw);
        out.plan = { tables: answer.tables, answer_tables: answer.answer_tables };
    }
    if (testedLabels(blocks).length && answer.status === "sat") out.rules_out = raw.rules_out;
    return out;
}

// A table's rows as the page shows them before any requirement: chosen values as "?".
export function tableSummary(t) {
    const unknown = new Set(t.unknown);
    const rows = t.rows.map((r) => r.map((v, i) => (unknown.has(t.columns[i]) ? "?" : v)));
    return { name: t.name, columns: t.columns, unknown: t.unknown, count: rows.length, sample: rows.slice(0, SAMPLE), ...(t.copies ? { copies: t.copies, repeated: t.repeated } : {}) };
}
