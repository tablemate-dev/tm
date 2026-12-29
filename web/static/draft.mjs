// The model draft as blocks (GLOBAL, TABLE, ANSWER, CONSTRAINT, OBJECTIVE, SOLVE), so that
// a proposal replaces the blocks it redefines and adds the others where they belong. Pure: no DOM.

const KEYWORD = /^\s*(GLOBAL|TABLE|ANSWER|CONSTRAINT|OBJECTIVE|SOLVE)\b\s*(.*)$/;
const ORDER = { GLOBAL: 1, TABLE: 2, ANSWER: 3, CONSTRAINT: 4, OBJECTIVE: 6, SOLVE: 7 };

// The block's identity: TABLE/GLOBAL by name, CONSTRAINT by its name. An OBJECTIVE is the only one, whatever its
// name, until there are several to choose from (byName).
export function blockKey(kind, rest) {
    if (kind === "TABLE" || kind === "GLOBAL") return `${kind} ${(rest.match(/^[A-Za-z_][\w]*/) || [""])[0]}`;
    if (kind === "CONSTRAINT") return `${kind} ${labelOf(rest) ?? rest.trim()}`;
    return kind;
}

// What names a CONSTRAINT or OBJECTIVE in what follows the keyword, or null.
function labelOf(rest) {
    return rest.match(/^\s*(?!(?:FOREACH|LOCAL|MUSTBE|MINIMIZE|MAXIMIZE)\b)([A-Za-z_]\w*)/)?.[1] ?? null;
}

// The texts' blocks (splitBlocks) with their OBJECTIVEs told apart by name in all, if one of them has several or a
// SOLVE, which chooses one; otherwise a proposal's OBJECTIVE takes the place of the model's.
function byName(...splits) {
    if (splits.some(({ blocks }) => blocks.some((b) => b.kind === "SOLVE") || blocks.filter((b) => b.kind === "OBJECTIVE").length > 1))
        for (const { blocks } of splits)
            for (const b of blocks.filter((o) => o.kind === "OBJECTIVE")) b.key = `OBJECTIVE ${blockInfo(b).label ?? ""}`.trim();
    return splits;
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
    return byName({ preamble, blocks })[0];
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
    const [d, p] = byName(splitBlocks(draft), splitBlocks(proposal));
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
    const [old, now] = byName(splitBlocks(before), splitBlocks(after)).map(({ blocks }) => new Map(blocks.map((b) => [b.key, text(b)])));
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
    for (const { blocks } of byName(...codes.map(splitBlocks))) {
        for (const block of blocks) {
            last.delete(block.key);
            last.set(block.key, block);
        }
    }
    return joinBlocks({ preamble: [], blocks: [...last.values()] });
}

// The proposal's blocks against the model: {text, shown, blocks, whole}. A proposal with a TABLE is
// the whole model (whole: true): text is it, and the model's blocks it lacks are removed. Otherwise
// it is a few blocks, which replace those of the same name: text is them, to merge(). shown is
// what changes (the new and changed blocks). Each block: {key, kind, label, status}, status
// "new", "changed" (it replaces a block of the model), "adds-columns" (a TABLE with UNKNOWN columns
// added, columns: their names), "renamed" (from: its old key; the same block under another name)
// or "removed" (whole proposals only); blocks the model already has as they are are left out.
export function compare(accepted, proposal) {
    const [a, p] = byName(splitBlocks(accepted), splitBlocks(proposal));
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

// The lines that differ between two versions of a text: [{line, old, new}], from line line (from 1) of
// before; old and new are the lines there, as text, without the indentation they share.
export function lineChanges(before, after) {
    const a = before.split("\n"), b = after.split("\n");
    // the longest common subsequence, from the end
    const common = Array.from({ length: a.length + 1 }, () => new Uint32Array(b.length + 1));
    for (let i = a.length - 1; i >= 0; i--)
        for (let j = b.length - 1; j >= 0; j--)
            common[i][j] = a[i] === b[j] ? common[i + 1][j + 1] + 1 : Math.max(common[i + 1][j], common[i][j + 1]);
    const out = [];
    for (let i = 0, j = 0; i < a.length || j < b.length;) {
        if (i < a.length && j < b.length && a[i] === b[j]) { i++; j++; continue; }
        const from = i, to = j;
        while ((i < a.length || j < b.length) && !(i < a.length && j < b.length && a[i] === b[j]))
            if (j >= b.length || (i < a.length && common[i + 1][j] >= common[i][j + 1])) i++;
            else j++;
        const text = (lines) => {
            const indent = Math.min(...lines.filter((l) => l.trim()).map((l) => l.search(/\S/)), 99);
            return lines.map((l) => l.slice(indent).trimEnd()).join("\n");
        };
        out.push({ line: from + 1, old: text(a.slice(from, i)), new: text(b.slice(to, j)) });
    }
    return out;
}

// What the translator corrects in a model with a proposal in it (corrected: src/correct.pl's text of
// proposed), if it is all in the blocks that the proposal changes in the model: {text, lines}. Else
// null: what the user wrote is never touched.
export function corrections(model, proposed, corrected) {
    if (!corrected) return null;
    const keys = new Set(compare(model, proposed).blocks.map((b) => b.key));
    const lines = lineChanges(proposed, corrected), own = new Set(model.split("\n"));
    const mayChange = ({ line, old }) => {
        const key = blockAt(proposed, line);
        return key ? keys.has(key) : !old.split("\n").some((l) => own.has(l));       // a comment above the blocks
    };
    return lines.length && lines.every(mayChange) ? { text: corrected, lines } : null;
}

// The model with a proposal (compare's) applied: the whole proposal, or its blocks merged in.
export function applied(model, proposal) {
    return proposal.whole ? proposal.text : merge(model, proposal.text).text;
}

// What a test needs to know of a block: {key, kind, label (a CONSTRAINT's or OBJECTIVE's name, or null), and name, of a GLOBAL}.
function blockInfo(b) {
    const [, kind, rest] = b.lines.find((l) => KEYWORD.test(l)).match(KEYWORD);
    return { key: b.key, kind: b.kind, label: kind === "CONSTRAINT" || kind === "OBJECTIVE" ? labelOf(rest) : null,
             ...(kind === "GLOBAL" ? { name: rest.match(/\w+/)?.[0] } : {}) };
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
    const [{ blocks: before }, { blocks: after }] = byName(splitBlocks(original), splitBlocks(proposed));
    const ranges = blockRanges(proposed).map((r, i) => ({ ...r, key: after[i].key }));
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
