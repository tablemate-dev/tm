// The tablemate language for the playground's editor (CodeMirror 6): highlighting by shape, as
// the VS Code grammar does (tools/vscode-tablemate/syntaxes), and by meaning: every use of a
// declared name (a TABLE, a GLOBAL, a column, a loop's or a LOCAL's name) gets the class of its
// declaration, as the VS Code extension's semantic tokens do (scan() is the same).

import { StreamLanguage, ViewPlugin, Decoration, RangeSetBuilder } from "./vendor/codemirror.js";

const BLOCKS = new Set(["GLOBAL", "TABLE", "ANSWER", "CONSTRAINT", "OBJECTIVE", "SOLVE"]);
const STATEMENTS = new Set(["FOREACH", "LOCAL", "MUSTBE", "MINIMIZE", "MAXIMIZE", "KNOWN", "UNKNOWN"]);
const CONNECTIVES = new Set(["IN", "FOR", "AND", "OR", "NOT", "WHENEVER", "OF", "ROWS", "IF", "THEN", "ELSE", "WITHOUT"]);
const FUNCTIONS = new Set(["SUM", "COUNT", "MAX", "MIN", "ABS", "DOMAIN", "ALLDIFFERENT", "FILE", "MAP"]);

// A keyword in another case where the keyword belongs, as the translator reads it (src/ir.pl's
// mistyped_keyword): connectives anywhere, block and statement keywords first on their line,
// functions before a parenthesis. The keyword, or null: elsewhere such a word is a name (a column Count, a guard Max).
const ANYWHERE = new Set(["IN", "FOR", "AND", "OR", "NOT", "WHENEVER", "OF", "IF", "THEN", "ELSE"]);
export function mistyped(word, atLineStart, rest) {
    const k = word.toUpperCase();
    if (k === word) return null;
    if (ANYWHERE.has(k)) return k;
    if (atLineStart && (BLOCKS.has(k) || STATEMENTS.has(k))) return k;
    if (FUNCTIONS.has(k) && /^\s*\(/.test(rest)) return k;
    return null;
}

// --- by shape ------------------------------------------------------------------------------------

const tablemateLanguage = StreamLanguage.define({
    name: "tablemate",
    startState: () => ({ after: null, solve: false }),
    token(stream, state) {
        if (stream.sol()) state.after = null;           // what follows a word ends with its line
        if (stream.eatSpace()) return null;
        if (stream.match("#")) {
            stream.skipToEnd();
            return "comment";
        }
        if (stream.match(/^"(?:\\.|[^"\\])*"?/)) return "string";
        if (stream.match(/^\d+/)) return "number";
        if (stream.match(/^(<=|>=|<>|!=|\.\.|\/\/|[=<>+\-*%^])/)) return "operator";
        if (stream.match(".")) {
            state.after = "dot";
            return "punctuation";
        }
        const word = stream.match(/^[A-Za-z_]\w*/);
        if (!word) {
            stream.next();
            return null;
        }
        const w = word[0], after = state.after;
        state.after = null;
        if (after === "dot") return "propertyName";
        if (BLOCKS.has(w) || STATEMENTS.has(w) || CONNECTIVES.has(w)) {
            if (w !== "WITHOUT" && w !== "THEN") state.solve = w === "SOLVE";                // its names may go on, on the next lines
            if (w === "CONSTRAINT" || w === "OBJECTIVE") state.after = "label";
            return "keyword";
        }
        if (after === "label" || state.solve) return "string";         // a block's name
        if (FUNCTIONS.has(w) && stream.match(/^\s*(?=\()/, false)) return "keyword";
        if (mistyped(w, !stream.string.slice(0, stream.start).trim(), stream.string.slice(stream.pos))) return "invalid";
        return /^[A-Z]/.test(w) ? "atom" : "variableName";
    },
    languageData: { commentTokens: { line: "#" } },
});

// --- by meaning: declared names ------------------------------------------------------------------

// The words and punctuation of the text, as {text, line, start}, without comments and quoted text.
function lex(text) {
    const tokens = [];
    text.split(/\r?\n/).forEach((source, line) => {
        for (const m of source.matchAll(/"(?:\\.|[^"\\])*"|#.*|[A-Za-z_]\w*|\d+|\S/g)) {
            if (m[0][0] === '"' || m[0][0] === "#") continue;
            tokens.push({ text: m[0], line, start: m.index });
        }
    });
    return tokens;
}

// [{token, type, declaration}] for every token that is a declared name: tables, lists and columns
// everywhere; rows and values named in a block (FOREACH x IN, FOR x IN, LOCAL x =), in their block.
export function scan(text) {
    const tokens = lex(text);
    const word = (i) => (tokens[i] && /^[A-Za-z_]/.test(tokens[i].text) ? tokens[i].text : null);
    const is = (i, t) => tokens[i] && tokens[i].text === t;
    const blocks = [];
    tokens.forEach((t) => {
        if (BLOCKS.has(t.text) || blocks.length === 0) blocks.push({ names: new Map(), solve: t.text === "SOLVE" });
        t.block = blocks[blocks.length - 1];
    });
    const global = new Map(), declarations = new Set();
    const declare = (i, type, names) => {
        if (!word(i) || names.has(tokens[i].text)) return;
        names.set(tokens[i].text, type);
        declarations.add(i);
    };
    tokens.forEach((t, i) => {
        if (t.text === "TABLE") declare(i + 1, "table", global);
        else if (t.text === "GLOBAL") declare(i + 1, "define", global);
        else if ((t.text === "KNOWN" || t.text === "UNKNOWN") && is(i + 1, "(")) {
            // the names in the parentheses, not what follows them: KNOWN (A, B) IN MAP(1..2, (x, y))
            for (let j = i + 1, depth = 0; tokens[j]; j++) {
                if (is(j, "(")) depth++;
                else if (is(j, ")") && --depth === 0) break;
                if (depth === 1 && (j === i + 1 || is(j, ","))) declare(j + 1, "column", global);
            }
        } else if (t.text === "KNOWN" || t.text === "UNKNOWN") declare(i + 1, "column", global);
        else if (t.text === "FOREACH" || t.text === "FOR") {
            // the names of its loops: after it, and after each comma that is not in brackets of its own
            for (let j = i, depth = 0; tokens[j] && depth >= 0 && (j === i || !(BLOCKS.has(tokens[j].text) || STATEMENTS.has(tokens[j].text))); j++) {
                if ("([".includes(tokens[j].text)) depth++;
                else if (")]".includes(tokens[j].text)) depth--;
                else if (depth === 0 && (j === i || is(j, ",")) && is(j + 2, "IN")) declare(j + 1, "variable", t.block.names);
            }
        } else if (t.text === "LOCAL" && is(i + 2, "=")) declare(i + 1, "variable", t.block.names);
    });
    const found = [];
    tokens.forEach((t, i) => {
        if (!word(i) || t.block.solve || is(i - 1, "CONSTRAINT") || is(i - 1, "OBJECTIVE")) return;     // a block's name is its own
        const type = is(i - 1, ".") ? (global.get(t.text) === "column" ? "column" : null)
            : t.block.names.get(t.text) || global.get(t.text);
        if (type) found.push({ token: t, type, declaration: declarations.has(i) });
    });
    return found;
}

function names(view) {
    const builder = new RangeSetBuilder();
    const doc = view.state.doc;
    for (const { token, type, declaration } of scan(doc.toString())) {
        const from = doc.line(token.line + 1).from + token.start;
        builder.add(from, from + token.text.length,
                    Decoration.mark({ class: `tm-${type}${declaration ? " tm-declaration" : ""}` }));
    }
    return builder.finish();
}

const declaredNames = ViewPlugin.fromClass(class {
    constructor(view) { this.decorations = names(view); }
    update(update) { if (update.docChanged) this.decorations = names(update.view); }
}, { decorations: (plugin) => plugin.decorations });

export function tablemate() {
    return [tablemateLanguage, declaredNames];
}
