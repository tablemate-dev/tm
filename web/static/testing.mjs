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
//
// "No plan" is reported as a fact, with the requirements that can't hold together: some requests
// have no plan.

export const SAMPLE = 4;

// The constraints whose effect is tested: those of blocks ({kind, label, empty}) with statements.
export function testedLabels(blocks) {
    return blocks.filter((b) => b.kind === "CONSTRAINT" && !b.empty && b.label).map((b) => b.label);
}

export function shapeTest(raw, blocks) {
    if (raw.status !== "ok") return { status: "error", error: raw.error, line: raw.line ?? null };
    const kinds = new Set(blocks.map((b) => b.kind));
    const answer = raw.answer;
    const out = { status: "ok", plans: { sat: "some", unsat: "none" }[answer.status] ?? "unknown" };
    if (answer.status === "unsat") out.conflict = answer.conflict || [];
    if (["TABLE", "GLOBAL", "ANSWER"].some((k) => kinds.has(k)))
        out.tables = answer.tables?.length ? answer.tables.map(tableSummary)
            : raw.tables.map(({ name, columns, unknown }) => ({ name, columns, unknown }));
    if (kinds.has("OBJECTIVE") && answer.status === "sat") {
        out.objective = answer.objective;
        out.plan = { tables: answer.tables, answer_tables: answer.answer_tables };
    }
    if (testedLabels(blocks).length && answer.status === "sat") out.rules_out = raw.rules_out;
    if (blocks.some((b) => b.kind === "CONSTRAINT" && b.empty)) out.empty = true;
    return out;
}

// A table's rows as the page shows them before any requirement: chosen values as "?".
export function tableSummary(t) {
    const unknown = new Set(t.unknown);
    const rows = t.rows.map((r) => r.map((v, i) => (unknown.has(t.columns[i]) ? "?" : v)));
    return { name: t.name, columns: t.columns, unknown: t.unknown, count: rows.length, sample: rows.slice(0, SAMPLE) };
}
