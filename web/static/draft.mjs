// The model draft as blocks (GLOBAL, TABLE, ANSWER, CONSTRAINT, OBJECTIVE), so that
// a proposal replaces the blocks it redefines and adds the others where they belong. Pure: no DOM.

const KEYWORD = /^\s*(GLOBAL|TABLE|ANSWER|CONSTRAINT|OBJECTIVE)\b\s*(.*)$/;
const ORDER = { GLOBAL: 1, TABLE: 2, ANSWER: 3, CONSTRAINT: 4, OBJECTIVE: 6 };

// The block's identity: TABLE/GLOBAL by name, CONSTRAINT by its quoted label.
export function blockKey(kind, rest) {
    if (kind === "TABLE" || kind === "GLOBAL") return `${kind} ${(rest.match(/^[A-Za-z_][\w]*/) || [""])[0]}`;
    if (kind === "CONSTRAINT") {
        const label = rest.match(/^"([^"]*)"/);
        return `${kind} ${label ? label[1].trim() : rest.trim()}`;
    }
    return kind;
}

// {preamble: lines before the first block, blocks: [{kind, key, lines}]}. Comment lines just
// above a block (no blank line between) belong to it.
export function splitBlocks(text) {
    const lines = text.replace(/\r\n/g, "\n").split("\n");
    const preamble = [], blocks = [];
    let current = preamble;
    for (const line of lines) {
        const m = line.match(KEYWORD);
        if (!m) {
            current.push(line);
            continue;
        }
        let k = current.length;
        while (k > 0 && /^\s*#/.test(current[k - 1])) k--;
        const comments = current.splice(k);
        current = [...comments, line];
        blocks.push({ kind: m[1], key: blockKey(m[1], m[2]), lines: current });
    }
    return { preamble, blocks };
}

const trimmed = (lines) => {
    const out = [...lines];
    while (out.length && !out[out.length - 1].trim()) out.pop();
    while (out.length && !out[0].trim()) out.shift();
    return out;
};

export function joinBlocks({ preamble, blocks }) {
    const parts = [];
    const pre = trimmed(preamble);
    if (pre.length) parts.push(pre.join("\n"));
    for (const b of blocks) parts.push(trimmed(b.lines).join("\n"));
    return parts.length ? parts.join("\n\n") + "\n" : "";
}

// Whether a code block of a reply is (part of) a model.
export const isModel = (code) => splitBlocks(code).blocks.length > 0;

// The draft with the proposal's blocks in it: {text, replaced: [key], added: [key]}.
export function merge(draft, proposal) {
    const d = splitBlocks(draft), p = splitBlocks(proposal);
    const replaced = [], added = [];
    for (const block of p.blocks) {
        const i = d.blocks.findIndex((b) => b.key === block.key);
        if (i >= 0) {
            d.blocks[i] = block;
            replaced.push(block.key);
            continue;
        }
        let at = d.blocks.length;
        while (at > 0 && ORDER[d.blocks[at - 1].kind] > ORDER[block.kind]) at--;
        d.blocks.splice(at, 0, block);
        added.push(block.key);
    }
    return { text: joinBlocks(d), replaced, added };
}

// What changed from one draft to another, block by block: {added, removed, changed} (block keys).
export function changes(before, after) {
    const text = (b) => b.lines.map((l) => l.trim()).filter((l) => l && !l.startsWith("#")).join("\n");
    const index = (draft) => new Map(splitBlocks(draft).blocks.map((b) => [b.key, text(b)]));
    const old = index(before), now = index(after);
    return {
        added: [...now.keys()].filter((k) => !old.has(k)),
        removed: [...old.keys()].filter((k) => !now.has(k)),
        changed: [...now.keys()].filter((k) => old.has(k) && old.get(k) !== now.get(k)),
    };
}

// The changes as a phrase ("changed TABLE tasks; added CONSTRAINT ..."), or "" if there are none.
export function describeChanges({ added, removed, changed }) {
    const part = (verb, keys) => (keys.length ? `${verb} ${keys.join(", ")}` : "");
    return [part("changed", changed), part("added", added), part("removed", removed)].filter(Boolean).join("; ");
}

// --- proposals ---------------------------------------------------------------------------------

const significant = (b) => b.lines.map((l) => l.replace(/#.*/, "").trim().replace(/\s+/g, " ")).filter(Boolean);

// One proposal from a reply's code blocks: the last version of each block, in the order of their
// last versions (an LLM may rewrite a block several times while it reasons).
export function proposalOf(codes) {
    const last = new Map();
    for (const code of codes) {
        for (const block of splitBlocks(code).blocks) {
            last.delete(block.key);
            last.set(block.key, block);
        }
    }
    return joinBlocks({ preamble: [], blocks: [...last.values()] });
}

// The proposal's blocks against the model: {text, shown, blocks, whole}. A proposal with a TABLE is
// the whole model (whole: true): text is it, and the model's blocks it lacks are removed. Otherwise
// it is a few blocks, which replace those of the same name: text is them, to merge(). shown is
// what changes (the new and changed blocks). Each block: {key, kind, label, empty, status}, status
// "new", "changed" (it replaces a block of the model), "adds-columns" (a TABLE with UNKNOWN columns
// added, columns: their names), "renamed" (from: its old key; the same block under another name)
// or "removed" (whole proposals only); blocks the model already has as they are are left out.
export function compare(accepted, proposal) {
    const a = splitBlocks(accepted), p = splitBlocks(proposal);
    const have = new Map(a.blocks.map((b) => [b.key, b]));
    const whole = p.blocks.some((b) => b.kind === "TABLE");
    const kept = [], blocks = [];
    for (const b of p.blocks) {
        const info = blockInfo(b);
        const old = have.get(b.key);
        if (!old) info.status = "new";
        else {
            const before = significant(old), after = significant(b);
            if (before.join("\n") === after.join("\n")) continue;
            const added = after.filter((l) => !before.includes(l));
            const same = before.every((l) => after.includes(l));
            if (b.kind === "TABLE" && same && added.length && added.every((l) => /^UNKNOWN\b/.test(l))) {
                info.status = "adds-columns";
                info.columns = added.map((l) => l.split(" ")[1]);
            } else info.status = "changed";
        }
        kept.push(b);
        blocks.push(info);
    }
    if (whole) {
        const proposed = new Set(p.blocks.map((b) => b.key));
        const body = (b) => significant(b).slice(1).join("\n");
        for (const old of a.blocks.filter((b) => !proposed.has(b.key))) {
            const twin = blocks.find((n) => n.status === "new" && n.kind === old.kind &&
                                            body(p.blocks.find((b) => b.key === n.key)) === body(old));
            if (twin) Object.assign(twin, { status: "renamed", from: old.key });
            else blocks.push({ ...blockInfo(old), status: "removed" });
        }
    }
    const shown = joinBlocks({ preamble: [], blocks: kept });
    const text = whole ? joinBlocks({ preamble: trimmed(p.preamble).length ? p.preamble : a.preamble, blocks: p.blocks }) : shown;
    return { text, shown, blocks, whole };
}

// The model with a proposal (compare's) applied: the whole proposal, or its blocks merged in.
export function applied(model, proposal) {
    return proposal.whole ? proposal.text : merge(model, proposal.text).text;
}

// What a test needs to know of a block: {key, kind, label (its quoted text, or null), empty}; empty is
// true for a CONSTRAINT with no statements: the tables or the objective are said to cover it.
function blockInfo(b) {
    const label = (b.lines[b.lines.findIndex((l) => /\S/.test(l) && !/^\s*#/.test(l))].match(/"([^"]*)"/) || [])[1];
    return { key: b.key, kind: b.kind, label: label?.trim() ?? null,
             empty: b.kind === "CONSTRAINT" && !/\b(FOREACH|LOCAL|MUSTBE)\b/.test(significant(b).join(" ").replace(/"[^"]*"/g, "")) };
}

// The blocks of a model's text with their lines (from 1): [{key, kind, from, to, last}], from the
// first line (its comments included, as splitBlocks counts them) to the line before the next
// block; last is its last line that isn't blank.
export function blockRanges(text) {
    const { preamble, blocks } = splitBlocks(text);
    let line = preamble.length + 1;
    return blocks.map((b) => {
        const from = line, to = line + b.lines.length - 1;
        line = to + 1;
        let last = to;
        while (last > from && !b.lines[last - from].trim()) last--;
        return { key: b.key, kind: b.kind, from, to, last, block: b };
    });
}

// The block a line of a model's text (from 1) is in, as blockInfo describes it, or null.
export function blockInfoAt(text, line) {
    const range = blockRanges(text).find((r) => line >= r.from && line <= r.to);
    return range ? blockInfo(range.block) : null;
}

// The key of the block that a line of a model's text (from 1) belongs to, or null.
export function blockAt(text, line) {
    return blockRanges(text).find((r) => line >= r.from && line <= r.to)?.key ?? null;
}

// A proposal under review, block by block: what the proposed text changes in the original, with
// lines (from 1) in the proposed text: [{key, status, from, last, old}]. status is "changed" (old:
// the block it replaces, its text; also a block renamed, old being the block under its old name),
// "new" (old: null) or "removed" (from: the line the block was before, last: from - 1; old: its
// text). Comments and blank lines don't make a block changed.
export function reviewChanges(original, proposed) {
    const text = (b) => trimmed(b.lines).join("\n");
    const body = (b) => significant(b).slice(1).join("\n");
    const before = splitBlocks(original).blocks, ranges = blockRanges(proposed);
    const keys = new Set(ranges.map((r) => r.key));
    const gone = before.filter((b) => !keys.has(b.key));
    const out = [];
    for (const r of ranges) {
        let old = before.find((b) => b.key === r.key);
        if (!old) {
            old = gone.find((b) => b.kind === r.kind && body(b) === body(r.block));     // renamed
            if (old) gone.splice(gone.indexOf(old), 1);
        }
        if (old && significant(old).join("\n") === significant(r.block).join("\n")) continue;
        out.push({ key: r.key, status: old ? "changed" : "new", from: r.from, last: r.last, old: old ? text(old) : null });
    }
    // a removed block goes back before the block that followed it in the original, if still there
    const lines = proposed.split("\n").length;
    for (const b of gone) {
        const next = before.slice(before.indexOf(b) + 1).map((n) => ranges.find((r) => r.key === n.key)).find(Boolean);
        const from = next ? next.from : lines + 1;
        out.push({ key: b.key, status: "removed", from, last: from - 1, old: text(b) });
    }
    const rank = (c) => (c.status === "removed" ? 0 : 1);        // at the same line, removed blocks first
    return out.sort((a, b) => a.from - b.from || rank(a) - rank(b));
}

// A model's request and its code: {request: its opening comment lines (up to the comments that
// belong to its first block), code: the rest}, each without the blank lines around it.
export function splitRequest(text) {
    const lines = text.replace(/\r\n/g, "\n").split("\n");
    const { preamble } = splitBlocks(text);
    let end = 0;
    while (end < preamble.length && (!preamble[end].trim() || /^\s*#/.test(preamble[end]))) end++;
    return { request: trimmed(lines.slice(0, end)).join("\n"), code: trimmed(lines.slice(end)).join("\n") };
}

// Whether a model has anything but comments and blank lines.
export const hasCode = (text) => text.split("\n").some((line) => line.trim() && !/^\s*#/.test(line));
