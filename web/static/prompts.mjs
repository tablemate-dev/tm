// What the assistant is told: the language (bench/guide_tablemate.md, as in the benchmark) and how to
// help in the playground; and a file's chat as the LLM's messages. Pure: no DOM.

import { DECIDING, STEPS } from "./tables-first.mjs";

export const GUIDANCE = `--- How you help ---

The user writes a tablemate model in an editor, and asks you for help when they want it. With a message you may get the model as it stands in the editor, its error, and the last time it was solved: each only when it is new to you. The request (the problem in words) is in the comments at the top of the model; keep them as they are.

The request is prose: find its requirements yourself. Each becomes a CONSTRAINT, named after what it requires; one that no choice of values could break gets no block, only a comment that says why (# each box has one row). The tables come first, with the ANSWER; a goal becomes the OBJECTIVE, named after the goal.

The editor is the user's. To propose, put one \`\`\`tablemate code block in your reply, of either kind: only the new or changed blocks, which replace those of the same name (TABLE name, CONSTRAINT name, OBJECTIVE) when the user applies them; or the whole model, with its TABLE blocks, which replaces the editor's: blocks it leaves out are removed, so send the whole model to rename or remove a block. Propose what the user asks for, and no more. Each proposal is tested: whether the model reads with it, whether a plan still meets every block, and whether a constraint rules out any plan at all; you see the test with the user's next message. "No plan" is not always a mistake: some requests have no plan. Answer questions plainly and briefly.

The user's model may end with a SOLVE, which is theirs: SOLVE goal WITHOUT c1, c2 says which OBJECTIVE to solve for, if there are several, and which CONSTRAINTs to leave out; SOLVE goal1 THEN goal2 is the best plan for goal1 and, among those, the best for goal2. Keep it as it is, unless they ask for something else.

When the model is solved you see the result, and for an example problem whether the plan is right against the correct answer.`;

export const FIX = "Please propose a fix. I'll decide whether to keep it.";

// The first message, sent by the button of an empty chat, for a model that already has more than its
// tables (otherwise they come first: tables-first.mjs).
export const WRITE = "Please write the tablemate model for this problem.";

// what: whose test it is, "The proposal" (the assistant's) or "The model" (a block of the editor).
export function testText(t, what = "The proposal") {
    if (!t) return "";
    if (t.status !== "ok") return `${what} does not read${t.block ? ` (in ${t.block})` : ""}: ${t.error}`;
    const out = [`${what} reads.`];
    for (const table of t.tables || [])
        if (table.count != null)
            out.push(`${table.name ? `TABLE ${table.name}` : "The table"}: ${table.count} rows; chosen: ${table.unknown.join(", ") || "nothing"}.`);
    const copies = copiesText(t.tables);
    if (copies) out.push(copies);
    if (t.unlimited?.length) out.push(unlimitedText(t.unlimited));
    if (t.fixed_parts?.length) out.push(fixedText(t.fixed_parts));
    if (t.unused?.length) out.push(`Not solved for, as the SOLVE says: ${t.unused.join(", ")}.`);
    if (t.plans === "none")
        out.push(t.conflict?.length
            ? `With it, no plan meets every block. These can't hold together:\n${t.conflict.map((c) => `- ${c}`).join("\n")}\nThat is right if the request has no plan; otherwise one of them forbids too much.`
            : "With it, no plan meets every block, even with no requirement: check the tables.");
    if (t.rules_out === true) out.push("It rules out some plans that the other blocks allow.");
    if (t.rules_out === false) out.push("It rules out no plan that the other blocks allow: as written, it adds nothing. That is right only if the tables already make it hold (then leave the block out, with a comment that says why).");
    if (t.objectives?.length > 1) out.push(`The best plan has ${t.objectives.map((o) => `${o.name} ${o.value}`).join(", then ")}.`);
    else if (t.objective != null) out.push(`The best plan has objective ${t.objective}.`);
    return out.join("\n");
}

// The corrections made to the assistant's blocks (draft.mjs's lineChanges), for it to know.
export function correctedText(lines) {
    if (!lines?.length) return "";
    const code = (text) => text.split("\n").map((l) => `    ${l}`).join("\n");
    return `Some lines you wrote are not tablemate, but could mean only one thing, so they were corrected. Write them this way from now on:\n\n${
        lines.map((c) => `${code(c.old)}\nis now\n${code(c.new)}`).join("\n\n")}\n\n`;
}

export function systemPrompt(language) {
    return `You help a user write a model in tablemate. This is its language:\n\n${language.trim()}\n\n${GUIDANCE}`;
}

// A cell as in the language: a list as (1, 2, 5).
export const cellText = (v) => (Array.isArray(v) ? `(${v.join(", ")})` : String(v));

function tableText(table) {
    const head = table.name ? `TABLE ${table.name}` : "TABLE";
    const rows = table.rows.map((r) => "  " + r.map(cellText).join(", "));
    return [head + ` (${table.columns.join(", ")})`, ...rows].join("\n");
}

// The tables of a plan split into those the ANSWER names (all, without an ANSWER) and the others.
export function answerTables(a) {
    const names = a.answer_tables;
    if (!names) return { answer: a.tables, others: [] };
    const named = (t) => t.name === null || names.includes(t.name);
    return { answer: a.tables.filter(named), others: a.tables.filter((t) => !named(t)) };
}

// The goals of a plan with their values, in their rank: [{name or null, value}].
export function objectivesOf(result) {
    const a = result.answer;
    if (a.objectives && result.goals?.length) return a.objectives.map((value, i) => ({ name: result.goals[i], value }));
    return a.objective === null ? [] : [{ name: result.objective_text ?? null, value: a.objective }];
}

// For a time-out with the first goals already proven: their best values, and the goal it stopped at. Else "".
export function settledText(result) {
    const { settled = [] } = result.answer, goals = result.goals ?? [];
    if (!settled.length || !goals[settled.length]) return "";
    return `${settled.map((v, i) => `the best ${goals[i]} is ${v}`).join(", ")}; the time ran out on ${goals[settled.length]}`;
}

// Tables with rows that are copies of others (src/service.pl's count, copies and repeated): a fact, which is a mistake
// if lists of values that go together were written as KNOWN lines of their own, or a tuple twice. "" if there are none.
export function copiesText(tables) {
    return (tables ?? []).filter((t) => t.copies).map((t) => {
        const known = t.columns.filter((c) => !t.unknown.includes(c));
        const count = `${t.name ?? "The table"} has ${t.count} rows, and ${t.copies === 1 ? "1 is a copy of another" : `${t.copies} are copies of others`}`;
        if (t.repeated?.length)
            return `${count}. ${t.repeated.map(({ columns, values }) => `Written more than once in the list of (${columns.join(", ")}): ${
                values.slice(0, TUPLES).map(cellText).join(", ")}${values.length > TUPLES ? `, and ${values.length - TUPLES} more` : ""}.`).join(" ")} ` +
                   "Every tuple is a row of its own. If the data has it once, write it once; if these are different things, add a column that tells them apart.";
        return `${count} (the same ${known.slice(0, -1).join(", ")} and ${known.at(-1)}). ` +
               `Every KNOWN line multiplies the rows. If these values go together, write them as tuples: KNOWN (${known.join(", ")}) IN ((${known.map(() => "value").join(", ")}), ...).`;
    }).join("\n");
}

const TUPLES = 8;

// The chosen columns that nothing limits (src/service.pl's unlimited). "" if there are none.
export function unlimitedText(columns) {
    if (!columns?.length) return "";
    const one = columns.length === 1;
    return `Nothing in the model limits ${columns.join(", ")}, or depends on ${one ? "it" : "them"}: any value of ${one ? "its range" : "their ranges"} is as good as another.`;
}

// The terms of the goals that no choice can change (src/service.pl's fixed_parts), such as a cost that was meant to depend
// on who does the job. Not a mistake in itself: a goal may add an amount that is always there. "" if there are none.
export function fixedText(parts) {
    return (parts ?? []).map(({ goal, aggregate, tables, value }) =>
        `Part of the goal ${goal}, its ${aggregate}${tables.length ? ` over ${tables.join(" and ")}` : " of known values"}, is ${value} whatever the solver chooses: ` +
        "it makes no plan better than another. If it should depend on what is chosen, use an UNKNOWN column in it.").join("\n");
}

// What is certain of a model that runs, for the assistant's second look: a test's (testing.mjs) copied rows, columns
// that nothing limits, parts of a goal that are fixed, and goals at 0 or below. Each was more common in gemma's wrong models than in its right ones. That
// a constraint rules out no plan was not (32% of the right, 24% of the wrong), so it isn't said here.
export function factsText(t) {
    const low = (t.low_goals ?? []).map((o) => `In the best plan, ${o.name ?? "the objective"} is ${o.value}${o.value < 0 ? ", below zero" : ""}.`);
    return [copiesText(t.tables), unlimitedText(t.unlimited), fixedText(t.fixed_parts), ...low].filter(Boolean).join("\n");
}

// A service result (src/service.pl) as text, for the LLM and for copying: the ANSWER's tables.
export function resultText(result) {
    if (result.status !== "ok") return `The model could not be run:\n${result.error}`;
    const a = result.answer;
    const copies = [copiesText(result.tables), unlimitedText(a?.unlimited), fixedText(result.fixed_parts)].filter(Boolean).join("\n");
    if (!a) return `The model reads correctly.${copies && `\n\n${copies}`}`;
    const leftOut = (result.left_out?.length ? `\n\nLeft out by the SOLVE: ${result.left_out.join(", ")}.` : "") + (copies && `\n\n${copies}`);
    if (a.status === "timeout") {
        const settled = settledText(result);
        return `The solver found no answer in time${settled && `: ${settled}`}.${leftOut}`;
    }
    if (a.status === "unsat")
        return (a.conflict.length
            ? `No plan. These constraints cannot hold together:\n${a.conflict.map((c) => `- ${c}`).join("\n")}`
            : "No plan, even with no constraint: check the tables.") + leftOut;
    const objective = objectivesOf(result).map((o) => `\nObjective${o.name ? ` (${o.name})` : ""}: ${o.value}`).join("");
    const { answer, others } = answerTables(a);
    const rest = others.length ? `\n\n(Not shown: ${others.map((t) => `TABLE ${t.name}`).join(", ")}.)` : "";
    return `The best plan:\n${answer.map(tableText).join("\n\n")}${objective}${leftOut}${rest}`;
}

// The plan's verdict against gold (bench/verdict.py) as text, for the LLM and the page.
export function verdictText(v) {
    if (v.status === "ok") {
        const broken = v.broken?.length
            ? `\n${v.broken.map((b) => `- Requirement ${b.number}: "${b.text}"`).join("\n")}`
            : "";
        return `Checked against the correct answer: ${v.note}${broken}`;
    }
    return `It could not be checked against the correct answer: ${v.note || v.error}`;
}

// The file's chat as the LLM's messages. A user message carries what was new to the LLM when it was
// sent (app.mjs sets it): the request, the model (with the user's edits), its error, the last
// result and its verdict; and the test of the last proposal, unless it was applied.
export function llmMessages(thread, language) {
    const out = [{ role: "system", content: systemPrompt(language) }];
    let feedback = "", looking = false;
    for (const m of thread.messages) {
        if (m.role === "assistant") {
            if (m.content.trim()) out.push({ role: "assistant", content: m.content });
            // a second look that proposes nothing leaves the test of the proposal it looked at
            if (m.proposal || !looking)
                feedback = correctedText(m.corrections) + (m.test && !m.applied ? `The test of your proposal:\n${testText(m.test)}\n\n` : "");
            continue;
        }
        if (m.role !== "user") continue;
        looking = !!m.auto;
        if (m.auto) {                               // sent by the page (the second look, or tables that don't read), as it is
            out.push({ role: "user", content: m.content });
            continue;
        }
        const request = m.request != null ? `The request:\n${quote(m.request)}\n\n` : "";
        const edits = m.edits ? `I edited the model myself: I ${m.edits}.\n` : "";
        const model = m.model == null ? "" : m.model.trim()
            ? `${edits}The model in the editor:\n\`\`\`tablemate\n${m.model.trim()}\n\`\`\`\n\n`
            : "The editor is empty.\n\n";
        const error = m.checkError ? `The model does not read:\n${m.checkError}\n\n` : "";
        const run = m.run ? `I solved the model:\n\n${resultText(m.run.result)}${m.run.verdict ? `\n\n${verdictText(m.run.verdict)}` : ""}\n\n` : "";
        out.push({ role: "user", content: feedback + request + model + error + run + (STEPS[m.step]?.told ?? m.content) + (m.deciding ? `\n\n${DECIDING}` : "") });
        feedback = "";
    }
    if (out.some((m) => m.role === "user" && /\bMAP\s*\(/.test(m.content))) out[0].content += `\n\n${MAPS}`;
    return out;
}

// The guide teaches tuples only, as MAP confuses a small LLM (bench/experiments/2026-12-label-pilot): it is told what
// MAP means when the user's model has one.
export const MAPS = "The user's model has a MAP, a short way to write tuples: KNOWN (Worker, Fee) IN MAP(1..3, (40, 65, 30)) is " +
    "KNOWN (Worker, Fee) IN ((1, 40), (2, 65), (3, 30)), and KNOWN (Job, Worker, Cost) IN MAP(1..2, 1..3, ((7, 4, 9), (3, 6, 2))) has a tuple " +
    "for each job and worker, ((1, 1, 7), (1, 2, 4), ...). Leave the user's as they are; in what you write, use tuples.";

const quote = (text) => text.split("\n").map((l) => `> ${l}`).join("\n");
