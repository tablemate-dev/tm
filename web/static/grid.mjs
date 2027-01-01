// A plan's table as grids: one for each chosen column, with one known column down, one across, and in the cells the
// chosen values. Only the values decide the layout: nothing in the model says how to show it.

const whole = (v) => Number.isInteger(v);
const differ = (rows, at) => new Set(rows.map((r) => JSON.stringify(at.map((i) => r[i])))).size === rows.length;

// The known columns that tell the rows apart: a cost or a weight, the same whenever the others are, is left out.
function keysOf(t) {
    let keys = t.columns.map((_, i) => i).filter((i) => !t.unknown.includes(t.columns[i]));
    if (!differ(t.rows, keys)) return [];
    for (const k of [...keys].reverse()) {
        const fewer = keys.filter((i) => i !== k);
        if (fewer.length && differ(t.rows, fewer)) keys = fewer;
    }
    return keys;
}

// A column's values: numbers in order, names as the rows have them.
function valuesOf(rows, i) {
    const values = [...new Set(rows.map((r) => r[i]))];
    return values.every(whole) ? values.sort((a, b) => a - b) : values;
}

// What the columns of a grid, the values of the known column `over`, can be grouped by: a known column that is no key
// and goes with it, as the day of a shift, with two values or more in each group, side by side. Another one that
// numbers or names them within the group, as the hour or the part of the day, takes their place in the header.
function groupsOf(t, keys, over, across) {
    const row = new Map(t.rows.map((r) => [r[over], r]));
    const known = t.columns.map((_, i) => i).filter((i) => !keys.includes(i) && !t.unknown.includes(t.columns[i]) && t.rows.every((r) => r[i] === row.get(r[over])[i]));
    const values = (i) => across.map((v) => row.get(v)[i]);
    const count = (i) => new Set(values(i)).size;
    for (const g of known) {
        const groups = [];
        for (const head of values(g)) {
            if (groups.at(-1)?.head === head) groups.at(-1).span++;
            else groups.push({ head, span: 1 });
        }
        if (groups.length < 2 || groups.length !== count(g) || groups.some((x) => x.span < 2)) continue;
        const label = known.find((i) => i !== g && count(i) < across.length && differ(across.map((v) => row.get(v)), [g, i]));
        return { name: t.columns[g], groups, label: label === undefined ? null : { name: t.columns[label], values: values(label) } };
    }
    return null;
}

/**
 * @param {{columns: string[], unknown: string[], rows: any[][]}} t
 * @returns {{title: string, corner: string, across: any[], groupedBy: string | null, groups: {head: any, span: number}[], lines: {head: any, cells: any[]}[]}[]}
 *   A cell is null (no such row), true or false (a 0..1 column), or a list of the values to write.
 *   [] if the table has no grid: it takes two known columns, or three with a 0..1 column.
 */
export function gridsOf(t) {
    const keys = t.rows.length ? keysOf(t) : [];
    if (keys.length !== 2 && keys.length !== 3) return [];
    return t.unknown.map((name) => {
        const c = t.columns.indexOf(name);
        const yesNo = t.rows.every((r) => r[c] === 0 || r[c] === 1);
        let inside = null, sides = keys;
        if (keys.length === 3) {
            if (!yesNo) return null;
            // the third goes in the cells: the last one that leaves at most one value in each
            const chosen = t.rows.filter((r) => r[c] === 1);
            const others = (k) => keys.filter((i) => i !== k);
            inside = [...keys].reverse().find((k) => differ(chosen, others(k))) ?? keys[2];
            sides = others(inside);
        }
        // names go down and numbers across; else the first goes down
        const numbers = sides.map((i) => t.rows.every((r) => whole(r[i])));
        const [down, over] = numbers[0] && !numbers[1] ? [sides[1], sides[0]] : sides;
        const cells = new Map();
        for (const r of t.rows) {
            const at = JSON.stringify([r[down], r[over]]);
            if (inside === null) cells.set(at, yesNo ? r[c] === 1 : [r[c]]);
            else cells.set(at, [...(cells.get(at) ?? []), ...(r[c] === 1 ? [r[inside]] : [])]);
        }
        const across = valuesOf(t.rows, over), grouped = groupsOf(t, keys, over, across);
        return {
            title: inside === null ? name : `${t.columns[inside]} where ${name} is 1`,
            corner: `${t.columns[down]} \\ ${grouped?.label?.name ?? t.columns[over]}`,
            across: grouped?.label?.values ?? across,
            groupedBy: grouped?.name ?? null,
            groups: grouped?.groups ?? [],
            lines: valuesOf(t.rows, down).map((head) => ({ head, cells: across.map((x) => cells.get(JSON.stringify([head, x])) ?? null) })),
        };
    }).filter(Boolean);
}

/** A list of texts in lined-up columns, two spaces apart. */
export function linedUp(rows) {
    const widths = rows[0].map((_, i) => Math.max(...rows.map((r) => [...r[i]].length)));
    return rows.map((r) => r.map((v, i) => v + " ".repeat(widths[i] - [...v].length)).join("  ").trimEnd()).join("\n");
}

/** A table's rows as text; text(value) writes a cell. */
export const rowsText = (t, text = String) => linedUp([t.columns, ...t.rows.map((r) => r.map(text))]);

/**
 * A grid as text: x for a filled square, a dot for an empty one, a dash where there is no row. With groups, a block for
 * each, one under the other, so that a week of shifts isn't one long line; their columns line up.
 */
export function gridText(g, text = String) {
    const cell = (v) => v === null ? "-" : v === true ? "x" : v === false || !v.length ? "." : v.map(text).join(", ");
    if (!g.groups.length) return `${g.title}\n${linedUp([[g.corner, ...g.across.map(text)], ...g.lines.map((l) => [text(l.head), ...l.cells.map(cell)])])}`;
    const size = Math.max(...g.groups.map((x) => x.span));
    let from = 0;
    const rows = g.groups.flatMap(({ head, span }) => {
        const part = (list) => [...list.slice(from, from + span), ...Array(size - span).fill("")];
        const block = [[`${g.groupedBy} ${text(head)}`, ...part(g.across.map(text))], ...g.lines.map((l) => [text(l.head), ...part(l.cells.map(cell))])];
        from += span;
        return block;
    });
    const lines = linedUp(rows).split("\n"), height = g.lines.length + 1;
    return `${g.title} (${g.corner})\n\n${g.groups.map((_, i) => lines.slice(i * height, (i + 1) * height).join("\n")).join("\n\n")}`;
}

/** Milliseconds as 598ms, 31s 598ms or 1m 5s 20ms. */
export function durationText(ms) {
    const minutes = Math.floor(ms / 60000), seconds = Math.floor(ms / 1000) % 60;
    return [minutes && `${minutes}m`, (minutes || seconds) && `${seconds}s`, `${ms % 1000}ms`].filter(Boolean).join(" ");
}
