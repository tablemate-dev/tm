// The tables first: for a request with no model yet, the assistant proposes its tables only, the
// user reviews and corrects them in the editor, and then it writes the rest. In a trial on
// gemma4:12b (five runs of 44 problems) a model written in these two steps was right more often
// than one written at once. Pure: no DOM.
import { UNDERSTAND } from "./understanding.mjs";
import { joinBlocks, proposalOf, splitBlocks } from "./draft.mjs";

// The two steps, and the one that may come before them (understanding.mjs): what the chat shows as the user's message, and what the assistant is told (the
// trial's messages, word for word).
export const STEPS = {
    understand: UNDERSTAND,
    tables: {
        shown: "Propose the tables for this problem first.",
        told: `Don't write the model yet: decide its tables first.

1. What do the requirements compare, count or add up? Those things are the rows.
2. Give two ways round for the main table, each as a sentence: "one row for each ..., which chooses its ...". For each, write how the hardest requirement would read.
3. Choose the one where the requirements read most simply.

Then write only the TABLE blocks you chose, with all the data of the request, in one \`\`\` code block.`,
    },
    model: {
        shown: "Now write the rest of the model with these tables.",
        told: "Now write the whole model with these tables (correct them if a requirement can't be written with them): the TABLE blocks, " +
              "a CONSTRAINT block for each of its requirements, named after what it requires, any GLOBAL you need, " +
              "and its OBJECTIVE, named after the goal, if the request has one. Reply with only the model, in one ``` code block.",
    },
};

// Added to what the user writes while the tables are being decided.
export const DECIDING = "(We are still deciding the tables. If this changes them, send only the TABLE blocks, all of them. Write the rest of the model only if I ask for it here.)";

const REST = ["CONSTRAINT", "OBJECTIVE", "SOLVE"];

// Whether a model's text has tables and nothing that uses them yet.
export function tablesOnly(text) {
    const kinds = splitBlocks(text).blocks.map((b) => b.kind);
    return kinds.includes("TABLE") && !kinds.some((k) => REST.includes(k));
}

// Whether the chat is at the tables: they were asked for, and the model's text has no more than them.
export function deciding(messages, text) {
    const step = messages.findLast((m) => m.step)?.step;
    return step === "tables" && !splitBlocks(text).blocks.some((b) => REST.includes(b.kind));
}

// The tables in a reply's code blocks, without the constraints it may have written too early.
export function tablesOf(codes) {
    return joinBlocks({ preamble: [], blocks: splitBlocks(proposalOf(codes)).blocks.filter((b) => !REST.includes(b.kind)) });
}

// What the assistant is told when its tables don't read (placed: the errors, by block).
export const unreadTables = (placed) => `Reading your tables failed:\n\n${placed}\n\nFix them and send all the TABLE blocks again, and only them.`;
