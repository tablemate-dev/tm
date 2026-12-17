// The model editor: CodeMirror 6 (vendored in vendor/codemirror.js, built from ../vendor-src) with
// the tablemate language, a marker on a line (the line of an error), and the review of a proposal:
// its text in the editor, each block it changes in green, the block it replaces (or removes) above
// it in red, with Keep and Discard.
import {
    EditorState, StateField, StateEffect, EditorView, Decoration, keymap, lineNumbers, drawSelection,
    syntaxHighlighting, classHighlighter, bracketMatching, defaultKeymap, history, historyKeymap,
    highlightActiveLine, indentWithTab, placeholder, ViewPlugin, RangeSetBuilder, WidgetType,
    undo, redo, undoDepth, redoDepth,
} from "./vendor/codemirror.js";
import { tablemate } from "./tablemate-lang.mjs";
import { blockRanges } from "./draft.mjs";

const setMarker = StateEffect.define();

// One decorated line: {line, kind} (kind "error"), or none.
const markerField = StateField.define({
    create: () => Decoration.none,
    update(decorations, transaction) {
        decorations = decorations.map(transaction.changes);
        for (const effect of transaction.effects) {
            if (!effect.is(setMarker)) continue;
            const marker = effect.value;
            if (!marker) decorations = Decoration.none;
            else {
                const doc = transaction.state.doc;
                const line = doc.line(Math.min(Math.max(marker.line, 1), doc.lines));
                decorations = Decoration.set([Decoration.line({ class: `mark-line mark-${marker.kind}` }).range(line.from)]);
            }
        }
        return decorations;
    },
    provide: (field) => EditorView.decorations.from(field),
});

// The block (GLOBAL, TABLE, CONSTRAINT...) at the cursor shaded, which is what "Test block" tests
// (draft.mjs's blockRanges, as the page counts them).
const blockActive = Decoration.line({ class: "block-active" });
const blockHead = Decoration.line({ class: "block-active block-head" });     // its first line keeps room for its button
function blockLines(view) {
    const doc = view.state.doc, cursor = doc.lineAt(view.state.selection.main.head).number;
    const builder = new RangeSetBuilder();
    const block = blockRanges(doc.toString()).find((r) => cursor >= r.from && cursor <= r.to);
    if (block) for (let n = block.from; n <= Math.min(block.last, doc.lines); n++)
        builder.add(doc.line(n).from, doc.line(n).from, n === block.from ? blockHead : blockActive);
    return builder.finish();
}

const blocks = ViewPlugin.fromClass(class {
    constructor(view) { this.decorations = blockLines(view); }
    update(update) { if (update.docChanged || update.selectionSet) this.decorations = blockLines(update.view); }
}, { decorations: (plugin) => plugin.decorations });

// A button at the top right of the block at the cursor ("Test block"), over the editor's text
// (which keeps clear of it: the block's first line has room on the right, .block-head).
function blockButton(button) {
    return ViewPlugin.fromClass(class {
        constructor(view) {
            this.view = view;
            view.scrollDOM.append(button);
            this.place();
        }
        update(update) {
            if (update.docChanged || update.selectionSet || update.geometryChanged || update.viewportChanged) this.place();
        }
        place() {
            const view = this.view;
            view.requestMeasure({
                read: () => {
                    const doc = view.state.doc, cursor = doc.lineAt(view.state.selection.main.head).number;
                    const block = blockRanges(doc.toString()).find((r) => cursor >= r.from && cursor <= r.to);
                    if (!block) return null;
                    const at = view.coordsAtPos(doc.line(Math.min(block.from, doc.lines)).from, 1);
                    if (!at) return null;
                    return at.top - view.scrollDOM.getBoundingClientRect().top + view.scrollDOM.scrollTop;
                },
                write: (top) => {
                    button.hidden = top === null;
                    if (top !== null) button.style.top = `${top}px`;
                },
            });
        }
        destroy() { button.remove(); }
    });
}

// --- the review of a proposal ---
// A change: {id (its order in the text, removed blocks where they were), status ("changed", "new", "removed"), from, to (the positions of its proposed lines
// in the doc, kept through edits; from = to for a removed block), old (the replaced text, or null)}.
const setReview = StateEffect.define();      // the changes, or [] to end
const dropChange = StateEffect.define();     // the id of a change decided

const reviewField = StateField.define({
    create: () => [],
    update(changes, transaction) {
        // A change moves past text put in at its start (a removed block put back comes before the
        // blocks after it), but for those before the block put back, in the order of the original.
        const decided = transaction.effects.find((e) => e.is(dropChange));
        const back = decided && changes.find((c) => c.id === decided.value);
        changes = changes.map((c) => {
            const from = transaction.changes.mapPos(c.from, back && c.id < back.id ? -1 : 1);
            return { ...c, from, to: c.status === "removed" ? from : transaction.changes.mapPos(c.to, 1) };
        });
        for (const effect of transaction.effects) {
            if (effect.is(setReview)) changes = effect.value;
            if (effect.is(dropChange)) changes = changes.filter((c) => c.id !== effect.value);
        }
        return changes;
    },
    provide: (field) => EditorView.decorations.compute([field], (state) => {
        const builder = new RangeSetBuilder();
        for (const c of state.field(field)) {
            builder.add(c.from, c.from, Decoration.widget({ widget: new ChangeWidget(c), block: true, side: -1 }));
            if (c.status === "removed") continue;
            for (let n = state.doc.lineAt(c.from).number, last = state.doc.lineAt(c.to).number; n <= last; n++)
                builder.add(state.doc.line(n).from, state.doc.line(n).from, Decoration.line({ class: "review-new" }));
        }
        return builder.finish();
    }),
});

// Above a change: its buttons, and the lines it replaces or removes, in red.
class ChangeWidget extends WidgetType {
    constructor(change) { super(); this.change = change; }
    eq(other) { return other.change.id === this.change.id && other.change.old === this.change.old && other.change.status === this.change.status; }
    toDOM(view) {
        const c = this.change;
        const box = document.createElement("div");
        box.className = `review-change review-${c.status}`;
        const bar = document.createElement("div");
        bar.className = "review-bar";
        const what = document.createElement("span");
        what.textContent = c.status === "new" ? "a new block" : c.status === "removed" ? "removes this block" : "changes this block";
        const button = (text, title, how) => {
            const b = document.createElement("button");
            b.className = `review-${how}`;
            b.textContent = text;
            b.title = title;
            b.onmousedown = (e) => { e.preventDefault(); decide(view, c.id, how); };
            return b;
        };
        bar.append(what, button("Keep", c.status === "removed" ? "Remove it" : "Keep the proposed block", "keep"),
                   button("Discard", c.status === "new" ? "Leave it out" : "Keep the model's block", "discard"));
        box.append(bar);
        if (c.old != null) {
            const old = document.createElement("pre");
            old.className = "review-old";
            old.textContent = c.old;
            box.append(old);
        }
        return box;
    }
    ignoreEvent() { return true; }
}

// The edit that discards a change: the proposed lines back to the old ones (or out, or back in).
function discardSpec(state, c) {
    const doc = state.doc;
    if (c.status === "removed") {
        // with a blank line before it and after it, whatever is around
        const before = doc.sliceString(Math.max(0, c.from - 2), c.from), after = doc.sliceString(c.from, c.from + 1);
        const lead = c.from === 0 ? "" : before.endsWith("\n\n") || (c.from === 1 && before === "\n") ? "" : before.endsWith("\n") ? "\n" : "\n\n";
        const tail = after && after !== "\n" ? "\n" : "";
        return { from: c.from, insert: lead + c.old + "\n" + tail };
    }
    if (c.status === "changed") return { from: c.from, to: c.to, insert: c.old };
    // a new block goes with the blank lines before it (after it, if it is first)
    let n = doc.lineAt(c.from).number;
    while (n > 1 && !doc.line(n - 1).text.trim()) n--;
    if (n > 1) return { from: doc.line(n - 1).to, to: c.to };
    let m = doc.lineAt(c.to).number;
    while (m < doc.lines && !doc.line(m + 1).text.trim()) m++;
    return { from: c.from, to: m < doc.lines ? doc.line(m + 1).from : doc.length };
}

function decide(view, id, how) {
    const c = view.state.field(reviewField).find((x) => x.id === id);
    if (!c) return;
    view.dispatch({ changes: how === "discard" ? discardSpec(view.state, c) : [], effects: dropChange.of(id) });
}

/**
 * @param {HTMLElement} parent
 * @param {{doc?: string, placeholder?: string, onChange?: (text: string) => void, keys?: Record<string, () => void>,
 *          blockAction?: HTMLElement, onHistory?: (h: {undo: boolean, redo: boolean}) => void}} options
 *   `keys` maps CodeMirror key names, e.g. "Mod-Enter", to handlers; `blockAction` is shown at the top right
 *   of the block at the cursor; `onHistory` is told whether there is something to undo, and to redo
 */
export function createEditor(parent, { doc = "", placeholder: hint = "", onChange = () => {}, keys = {}, blockAction = null,
                                        onHistory = () => {} } = {}) {
    const extraKeys = Object.entries(keys).map(([key, run]) => ({ key, run: () => (run(), true), preventDefault: true }));
    let settled = null;                 // while reviewing: called with the text once every change is decided
    let finished = null;                // the promise of the last onSettled
    let can = null;
    const afterUpdate = (update) => {
        if (update.docChanged) onChange(update.state.doc.toString());
        const now = { undo: undoDepth(update.state) > 0, redo: redoDepth(update.state) > 0 };
        if (now.undo !== can?.undo || now.redo !== can?.redo) onHistory((can = now));
        if (settled && !update.state.field(reviewField).length) {
            const done = settled, text = update.state.doc.toString();
            settled = null;
            // not within the update: the page may dispatch
            finished = new Promise((resolve) => queueMicrotask(async () => { await done(text); resolve(); }));
        }
    };
    const extensions = [
        lineNumbers(),
        placeholder(hint),
        history(),
        drawSelection(),
        highlightActiveLine(),
        bracketMatching(),
        tablemate(),
        syntaxHighlighting(classHighlighter),
        markerField,
        blocks,
        ...(blockAction ? [blockButton(blockAction)] : []),
        EditorView.lineWrapping,      // long lines (tables of tuples) wrap: no scrolling sideways
        keymap.of([...extraKeys, indentWithTab, ...defaultKeymap, ...historyKeymap]),
        reviewField,
        EditorView.updateListener.of(afterUpdate),
    ];
    const view = new EditorView({ parent, state: EditorState.create({ doc, extensions }) });
    const lineOf = (n) => view.state.doc.line(Math.min(Math.max(n, 1), view.state.doc.lines));
    return {
        view,
        getDoc: () => view.state.doc.toString(),
        /** Another model's text: a fresh editor, with nothing to undo (and no review, no marker). */
        open(text) {
            settled = null;
            view.setState(EditorState.create({ doc: text, extensions }));
            onHistory((can = { undo: false, redo: false }));
        },
        /** Replaces the text, keeping the cursor where it was (as far as the new text allows). */
        setDoc(text) {
            if (text === view.state.doc.toString()) return;
            const head = Math.min(view.state.selection.main.head, text.length);
            view.dispatch({ changes: { from: 0, to: view.state.doc.length, insert: text }, selection: { anchor: head },
                            effects: setMarker.of(null) });
        },
        /** Replaces the whole text as an edit (Ctrl+Z gives the old one back), the cursor at the start. */
        replaceAll(text) {
            view.dispatch({ changes: { from: 0, to: view.state.doc.length, insert: text }, selection: { anchor: 0 }, scrollIntoView: true });
        },
        /** Marks a line ({line, kind}); null clears the mark. */
        mark: (marker) => view.dispatch({ effects: setMarker.of(marker) }),
        /** Selects a line and scrolls to it. */
        goToLine(n) {
            const line = lineOf(n);
            view.dispatch({ selection: { anchor: line.from, head: line.to }, scrollIntoView: true });
            view.focus();
        },
        /**
         * Shows `proposed` in the editor, with its changes (draft.mjs's reviewChanges: lines from 1),
         * each with Keep and Discard; `onSettled(text)` is called once every change is decided.
         */
        review(proposed, changes, onSettled) {
            settled = null;
            if (proposed !== view.state.doc.toString()) {
                const head = Math.min(view.state.selection.main.head, proposed.length);
                view.dispatch({ changes: { from: 0, to: view.state.doc.length, insert: proposed }, selection: { anchor: head },
                                effects: setMarker.of(null) });
            }
            const doc = view.state.doc;
            const at = (n) => (n > doc.lines ? doc.length : doc.line(n).from);
            const review = changes.map((c, id) => ({
                id, status: c.status, old: c.old,
                from: at(c.from), to: c.status === "removed" ? at(c.from) : doc.line(Math.min(c.last, doc.lines)).to,
            }));
            settled = onSettled;
            view.dispatch({ effects: setReview.of(review) });
        },
        /** Decides every change still open: "keep" or "discard". Resolves once onSettled has run. */
        async settle(how) {
            if (!settled) return;
            const open = view.state.field(reviewField);
            const specs = how === "discard" ? open.map((c) => discardSpec(view.state, c)) : [];
            view.dispatch({ changes: specs, effects: setReview.of([]) });
            await finished;
        },
        /** Leaves the review undecided (another model is opened). */
        dropReview() {
            if (!settled) return;
            settled = null;
            view.dispatch({ effects: setReview.of([]) });
        },
        reviewing: () => settled !== null,
        undo: () => (undo(view), view.focus()),
        redo: () => (redo(view), view.focus()),
        cursorLine: () => view.state.doc.lineAt(view.state.selection.main.head).number,
        focus: () => view.focus(),
    };
}
