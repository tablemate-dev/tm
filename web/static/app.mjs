// The playground: a model in the editor, checked as it is typed and solved on demand; its request
// (the problem in words) is in comments at its top. The assistant (a local LLM) is optional: it
// sees the editor, and its proposals are tested and reviewed in the editor, block by block.
// Models are saved as files; all outside calls go through api.mjs; draft.mjs merges blocks.

import { llm, solver, judge, store, loadConfig } from "./api.mjs";
import { merge, isModel, changes, describeChanges, proposalOf, compare, applied, blockAt, blockInfoAt, reviewChanges, splitRequest, hasCode, corrections } from "./draft.mjs";
import { render, escape } from "./markdown.mjs";
import { durationText, gridsOf, gridText, rowsText } from "./grid.mjs";
import { createEditor } from "./editor.mjs";
import { placed, saysRight, secondLook } from "./second-look.mjs";
import { STEPS, deciding, tablesOf, tablesOnly, unreadTables } from "./tables-first.mjs";
import { ENOUGH, MOST, answerText, factsOf, tally, verdictOf, vote } from "./voting.mjs";
import { UNDERSTAND, understanding, understandingMessages } from "./understanding.mjs";
import { viewTable } from "./testing.mjs";
import { llmMessages, answerTables, FIX, WRITE, testText, cellText, objectivesOf, settledText, correctedText, copiesText, unlimitedText, fixedText, factsText } from "./prompts.mjs";
import { openMenu } from "./menu.mjs";
import { confirmDialog } from "./dialog.mjs";
import { showAbout, llmLine } from "./about.mjs";
import { createPanel } from "./panels.mjs";
import { shareLink, readShare } from "./share.mjs";

const $ = (id) => document.getElementById(id);
const now = () => new Date().toISOString();
const newId = () => Date.now().toString(36) + Math.random().toString(36).slice(2, 8);
const MODEL_KEY = "tablemate.model", LOG_KEY = "tablemate.log", SOLVER_KEY = "tablemate.solver";

let config = { language: "", examples: [] };
let file = freshFile();
let summaries = [];
let assistant = false;            // whether a local LLM is reachable
let llmModels = [];               // the local LLMs it can run on
let controller = null;            // the reply being streamed, to stop it
let solving = false;
let looking = false;               // whether it is for another plan, with the last one in sight
let solverRun = null;             // the run or block test under way, to stop it (an AbortController)
let checkTimer, saveTimer, searchTimer, lastCheck = null;
let checked = null;               // the last check: {draft, status, error}
let blockTest = null;             // the last "Test block": {draft, key, test, testing}
let voting = null;                // the vote under way: its message
let compared = null;              // the models of a vote side by side: {vote: its message, places: [attempt]}, two at most
let editor = null;                // the model's editor (editor.mjs)
let shown = null;                 // what is below the editor: "test" (blockTest), "running" (a solve under way), "run" (the last solve), "vote" (compared) or null
let sidebar = null, assistantPanel = null;     // the side panels (panels.mjs)
const testButton = document.createElement("button");     // "Test block", in the editor (editor.mjs)

function freshFile() {
    // draft: the model (its request, the problem in words, in comments at its top); request: what
    // was the request before it went into the model (moved there when opened, see show); runs: its
    // solves (the last is shown); messages: the chat with the assistant; seen: what the assistant
    // last saw (model,
    // run); events: the session log, when it is recorded; review: the proposal being reviewed in
    // the editor ({original: the model before it, message: its reply's time}), or null
    return { id: newId(), title: "Untitled model", created: now(), updated: now(), pinned: false, source: null,
             request: "", draft: "", runs: [], messages: [], seen: {}, events: [], review: null };
}

// A file saved by the earlier UI, which formalized a request piece by piece.
function upgrade(f) {
    if (f.runs) return f;
    const request = f.messages.find((m) => m.kind === "request");
    return { ...f, request: request?.content || "",
             runs: f.messages.filter((m) => m.role === "result").map(({ draft, result, verdict, time }) => ({ draft, result, verdict, time })),
             messages: f.messages.filter((m) => m.role === "assistant" || (m.role === "user" && !m.kind)), seen: {} };
}

function log(type, data = {}) {
    // not in the static build: the log would stay in the visitor's browser, read by nobody
    if (!config.static && localStorage.getItem(LOG_KEY) === "on") file.events.push({ t: now(), type, ...data });
}

const busy = () => controller !== null || solving;

// --- saving and the sidebar ------------------------------------------------------------------

function scheduleSave() {
    clearTimeout(saveTimer);
    saveTimer = setTimeout(save, 400);
}

async function save() {
    clearTimeout(saveTimer);
    if (!file.draft.trim() && !file.request.trim() && !file.messages.length) return;
    file.updated = now();
    try {
        await store.save(file);
        if (location.hash.slice(1) !== file.id) history.replaceState(null, "", `#${file.id}`);
        await refreshFiles();
    } catch (e) {
        notice(`Could not save the model: ${e.message}`);
    }
}

async function refreshFiles() {
    const query = $("search").value.trim();
    summaries = await store.list(query);
    renderFiles(query);
}

const svg = (body) => `<svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" stroke-width="2" \
stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${body}</svg>`;
const PIN = svg('<path d="M12 17v5"/><path d="M9 3h6M10 3v7l-4 4v3h12v-3l-4-4V3"/>');
const TRASH = svg('<path d="M3 6h18"/><path d="M8 6V4h8v2"/><path d="M6 6l1 15h10l1-15"/><path d="M10 11v6M14 11v6"/>');
const DOTS = svg('<circle cx="5" cy="12" r="1.2"/><circle cx="12" cy="12" r="1.2"/><circle cx="19" cy="12" r="1.2"/>');
const SHARE = svg('<circle cx="18" cy="5" r="3"/><circle cx="6" cy="12" r="3"/><circle cx="18" cy="19" r="3"/><path d="M8.6 13.5l6.8 4M15.4 6.5l-6.8 4"/>');
const DOWNLOAD = svg('<path d="M12 3v12"/><path d="M7 10l5 5 5-5"/><path d="M5 21h14"/>');
const TEXT = svg('<path d="M14 3H6v18h12V7z"/><path d="M14 3v4h4"/><path d="M9 12h6M9 16h6"/>');
const COPY = svg('<rect x="9" y="9" width="12" height="12" rx="2"/><path d="M5 15V5a2 2 0 0 1 2-2h10"/>');
const ERASE = svg('<path d="M20 20H8l-5-5 10-10 8 8-6 6"/><path d="M6 12l7 7"/>');
const CODE = svg('<path d="M8 7l-5 5 5 5M16 7l5 5-5 5"/>');
const UNDO = svg('<path d="M9 14L4 9l5-5"/><path d="M4 9h10.5a5.5 5.5 0 0 1 0 11H11"/>');
const REDO = svg('<path d="M15 14l5-5-5-5"/><path d="M20 9H9.5a5.5 5.5 0 0 0 0 11H13"/>');
const CHECK = svg('<path d="M5 12l5 5 9-10"/>');
const INFO = svg('<circle cx="12" cy="12" r="9"/><path d="M12 11v5M12 8h.01"/>');
const CLOSE = svg('<path d="M6 6l12 12M18 6L6 18"/>');
const LEFT_PANEL = svg('<rect x="3" y="4" width="18" height="16" rx="2"/><path d="M9 4v16"/>');
const RIGHT_PANEL = svg('<rect x="3" y="4" width="18" height="16" rx="2"/><path d="M15 4v16"/>');

function iconButton(icon, title, onclick) {
    const b = document.createElement("button");
    b.className = "icon";
    b.innerHTML = icon;
    b.title = title;
    b.setAttribute("aria-label", title);
    b.onclick = onclick;
    return b;
}

function fileItem(t) {
    const li = document.createElement("li");
    li.classList.toggle("active", t.id === file.id);
    const a = document.createElement("a");
    a.textContent = t.title || "Untitled";
    a.title = t.title || "";
    a.onclick = () => openFile(t.id);
    const more = iconButton(DOTS, "More", () => openMenu(more, [
        { icon: PIN, label: t.pinned ? "Unpin model" : "Pin model", action: () => setPinned(t.id, !t.pinned) },
        { icon: SHARE, label: "Share model", title: "Copy a link that opens this model (it is in the link itself: no server keeps it)",
          action: () => shareFile(t.id) },
        { icon: DOWNLOAD, label: "Download model", action: () => exportFile(t.id, "model") },
        { icon: TEXT, label: "Export Prolog", title: "The Prolog the model is translated into, to run with tablemate's src/tablemate.pl",
          action: () => exportFile(t.id, "prolog") },
        { icon: TRASH, label: "Delete", action: () => deleteFile(t) },
    ]));
    more.classList.add("more");
    li.append(a, more);
    return li;
}

// A link that carries the model (share.mjs), copied: whoever opens it gets a copy of their own.
async function shareFile(id) {
    const f = id === file.id ? file : await store.get(id);
    if (!f.draft.trim()) return notice("The model is empty: there is nothing to share.");
    const link = await shareLink(location.origin + location.pathname, { title: f.title, model: f.draft, source: f.source });
    try {
        await navigator.clipboard.writeText(link);
        toast(`Link copied (${Math.ceil(link.length / 100) / 10} KB): it opens a copy of this model.`);
    } catch (e) {
        notice(`Could not copy the link: ${e.message}`);
    }
    log("share", { chars: link.length });
}

// A shared model (the link's fragment) as a new model of this browser's, or false if there is none.
async function openShared() {
    const shared = await readShare(location.hash);
    if (!shared) return false;
    const f = freshFile();
    Object.assign(f, { title: shared.title, draft: shared.model, source: shared.source });
    history.replaceState(null, "", location.pathname);
    show(f);
    await save();
    toast("Opened a shared model: it is a new model in your list.");
    log("open-shared", { chars: shared.model.length });
    return true;
}

let toastTimer = 0;
function toast(text) {
    clearTimeout(toastTimer);
    $("toast").textContent = text;
    $("toast").hidden = false;
    toastTimer = setTimeout(() => ($("toast").hidden = true), 4000);
}

// A model's text as a .tm file, or the Prolog it is translated into as a .pl, downloaded.
async function exportFile(id, what) {
    const f = id === file.id ? file : await store.get(id);
    if (!f.draft.trim()) return notice("The model is empty.");
    let text = f.draft;
    if (what === "prolog") {
        const r = await solver.check(f.draft).catch((e) => ({ status: "error", error: e.message }));
        if (r.status !== "ok") return notice(`The model doesn't read, so it has no Prolog yet: ${r.error}`);
        // the library is loaded from where this solver has it: the file says where it is instead
        text = r.prolog.replace(/^:- use_module\('[^']*tablemate'\)\.$/m,
            "% tablemate's library (src/tablemate.pl of github.com/tablemate-dev/tm). The best plan, or a\n" +
            "% minimal conflict: swipl -p library=TABLEMATE/src TABLEMATE/src/answer.pl THIS-FILE.pl\n" +
            ":- use_module(library(tablemate)).");
    }
    const name = (f.title || "model").replace(/[^\w.-]+/g, "-").replace(/^-+|-+$/g, "") || "model";
    const a = document.createElement("a");
    a.href = URL.createObjectURL(new Blob([text.endsWith("\n") ? text : text + "\n"], { type: "text/plain" }));
    a.download = `${name}.${what === "model" ? "tm" : "pl"}`;
    a.click();
    setTimeout(() => URL.revokeObjectURL(a.href), 1000);
    log("export", { what });
}

function renderFiles(query) {
    const fill = (id, list) => {
        $(id).replaceChildren(...list.map(fileItem));
        $(`${id}-section`).hidden = !list.length && id !== "results";
    };
    $("results-section").hidden = !query;
    if (query) {
        fill("results", summaries);
        $("pinned-section").hidden = $("recent-section").hidden = true;
        if (!summaries.length) $("results").innerHTML = '<li class="muted">&nbsp;No model matches.</li>';
        return;
    }
    fill("pinned", summaries.filter((t) => t.pinned));
    fill("recent", summaries.filter((t) => !t.pinned));
}

function renderExamples() {
    const domains = [...new Set(config.examples.map((e) => e.domain))];
    $("examples").replaceChildren(...domains.map((domain) => {
        const details = document.createElement("details");
        const summary = document.createElement("summary");
        summary.textContent = domain;
        const ul = document.createElement("ul");
        for (const ex of config.examples.filter((e) => e.domain === domain)) {
            const li = document.createElement("li");
            const a = document.createElement("a");
            a.textContent = ex.id;
            if (ex.reference) a.insertAdjacentHTML("beforeend", '<span class="has-model" title="with its reference model">●</span>');
            a.title = uncommented(splitRequest(ex.model).request).slice(0, 300);
            a.onclick = () => startExample(ex);
            li.append(a);
            ul.append(li);
        }
        details.append(summary, ul);
        return details;
    }));
}

async function setPinned(id, pinned) {
    const t = id === file.id ? file : await store.get(id);
    t.pinned = pinned;
    await store.save(t);
    await refreshFiles();
}

async function deleteFile(t) {
    const yes = await confirmDialog({ title: "Delete this model?", body: `"${t.title}" will be deleted, with its runs and chat. This can't be undone.`,
                                      confirmLabel: "Delete" });
    if (!yes) return;
    await store.remove(t.id);
    if (t.id === file.id) newFile();
    await refreshFiles();
}

// --- files -----------------------------------------------------------------------------------

function show(f) {
    stop();
    stopSolver();
    editor.dropReview();                // the review stays pending in the model it belongs to
    file = upgrade(f);
    blockTest = compared = null;
    shown = file.runs.length ? "run" : null;
    $("title").value = file.title;
    if (file.request.trim()) {
        // saved before the request went into the model: it goes there, as comments
        const request = commented(file.request);
        if (!file.draft.startsWith(request)) file.draft = file.draft.trim() ? `${request}\n\n${file.draft}` : `${request}\n\n`;
        file.request = "";
        scheduleSave();
    }
    setDraft(file.draft);
    const reviewed = file.review && file.messages.find((m) => m.time === file.review.message && m.proposal);
    if (reviewed) editor.review(file.draft, reviewChanges(file.review.original, file.draft), (text) => settled(reviewed, text));
    else file.review = null;
    lastCheck = null;
    checked = null;
    $("toggle-code").hidden = !exampleOf(file)?.reference;
    renderOutput();
    renderMessages();
    renderFiles($("search").value.trim());
    check();
}

function newFile() {
    history.replaceState(null, "", location.pathname);
    show(freshFile());
    editor.focus();
}

async function openFile(id) {
    try {
        show(await store.get(id));
        history.replaceState(null, "", `#${id}`);
    } catch (e) {
        notice(`Could not open the model: ${e.message}`);
    }
}

// A text as comment lines of a model, for the request at its top (as web/examples.py writes them),
// and back.
const commented = (text) => text.trim().split("\n").map((line) => (line.trim() ? `# ${line.trimEnd()}` : "#")).join("\n");
const uncommented = (text) => text.split("\n").map((line) => line.replace(/^\s*# ?/, "")).join("\n");

// An example: a new model of it; its plan is checked against gold when solved. It starts with its
// request only, for the user (and the assistant) to model, or, in the static build, which has no
// assistant, with its reference model too; the code toggle switches.
function startExample(ex) {
    const f = freshFile();
    f.title = `${ex.domain}/${ex.id}`;
    f.source = { domain: ex.domain, id: ex.id };
    const { request } = splitRequest(ex.model);
    f.draft = config.static ? ex.model : `${request}\n\n`;
    history.replaceState(null, "", location.pathname);
    show(f);
    editor.focus();                 // the cursor on line 1, as for any model opened
    log("example", { domain: ex.domain, id: ex.id });
}

// The example a model started from, if any (with its reference model, when it has one).
function exampleOf(f) {
    return f.source && config.examples.find((e) => e.domain === f.source.domain && e.id === f.source.id);
}

// The code toggle: the example's reference model under the request, or the request alone. The
// request, as it is in the editor, stays; Ctrl+Z gives back what was there.
function toggleCode() {
    const ex = exampleOf(file);
    if (!ex?.reference) return;
    if (file.review) return notice(REVIEW_FIRST);
    const { request } = splitRequest(file.draft);
    const showing = hasCode(file.draft);
    const code = showing ? "" : splitRequest(ex.model).code;
    editor.replaceAll(`${request}\n\n${code}${code ? "\n" : ""}`);
    editor.focus();
    log("toggle-code", { domain: ex.domain, id: ex.id, code: !showing });
}

function notice(text) {
    $("notice").textContent = text;
    $("notice").hidden = !text;
}

// --- the output: the last solve --------------------------------------------------------------

// One thing at a time below the editor: the last block test or the last solve, closed with its ✕. While
// one is under way there is no ✕: Stop (or Stop test) stops it, and closing shouldn't.
let outputOf = null;               // what the card was last made for: made again, it stays scrolled where it was
function renderOutput() {
    if (compared && shown !== "vote") {         // something else took its place
        compared = null;
        renderMessages();
    }
    const run = file.runs.at(-1);
    const card = shown === "test" && blockTest ? blockTestCard(blockTest) : shown === "running" ? runningCard() : shown === "run" && run ? resultCard(run)
        : shown === "vote" && compared ? comparisonCard() : null;
    if (card) {
        const head = document.createElement("div"), body = document.createElement("div");   // only the body scrolls
        head.className = "card-head";
        head.append(...card.querySelectorAll(":scope > h3, :scope > .plan-buttons"));
        if (!blockTest?.testing && shown !== "running" && !looking) {
            const close = iconButton(CLOSE, "Close", () => {
                shown = null;
                blockTest = null;
                renderOutput();
            });
            close.classList.add("close");
            head.append(close);
        }
        body.className = "card-body";
        body.classList.toggle("comparison", shown === "vote");
        body.append(...card.childNodes);
        card.replaceChildren(head, ...(body.hasChildNodes() ? [body] : []));
    }
    const made = card && (shown === "run" ? run.first ?? run.time : shown === "test" ? blockTest : shown === "vote" ? compared : null);
    const scrolled = made && made === outputOf ? $("output").querySelector(".card-body")?.scrollTop : 0;
    outputOf = made;
    $("output").replaceChildren(...(card ? [card] : []));
    if (scrolled) $("output").querySelector(".card-body").scrollTop = scrolled;
    updateControls();
}

// Stops the run or the block test under way: its solver is killed, and nothing is recorded.
function stopSolver() {
    solverRun?.abort();
}

// The test of the block at the cursor (web/piece.py, as for the assistant's proposals).
async function testBlock() {
    if (solving || blockTest?.testing) return;
    const block = blockInfoAt(file.draft, editor.cursorLine());
    if (!block) return notice("Put the cursor in a block (TABLE, CONSTRAINT, OBJECTIVE...) to test it.");
    notice("");
    blockTest = { draft: file.draft, key: block.key, testing: true };
    shown = "test";
    renderOutput();
    const t = blockTest;
    const run = solverRun = new AbortController();
    updateControls();
    try {
        t.test = await solver.test(file.draft, [{ kind: block.kind, label: block.label, name: block.name }], run.signal);
    } catch (e) {
        if (run.signal.aborted) {
            if (solverRun === run) solverRun = null;
            if (t === blockTest) {
                blockTest = shown = null;
                notice("Test stopped.");
            }
            renderOutput();
            return;
        }
        t.test = { status: "error", error: `the test could not run: ${e.message}` };
    }
    if (solverRun === run) solverRun = null;
    delete t.testing;
    log("test-block", { block: block.key, status: t.test.status, plans: t.test.plans ?? null, rules_out: t.test.rules_out ?? null });
    if (t === blockTest) renderOutput();
}

function blockTestCard(t) {
    const card = document.createElement("div");
    const stale = t.draft !== file.draft ? '<span class="muted"> · the model has changed since</span>' : "";
    if (t.testing) {
        card.className = "card";
        card.innerHTML = `<h3>Testing ${escape(t.key)}…</h3>`;
        return card;
    }
    const r = t.test;
    const warn = r.status === "ok" && (r.plans === "none" || r.rules_out === false || r.view?.possible === null);
    card.className = `card ${r.status !== "ok" ? "error" : warn ? "unsat" : "sat"}`;
    card.innerHTML = `<h3>Test of ${escape(t.key)}${stale}</h3>${r.view ? "" : `<pre class="test">${escape(testText(r, "The model"))}</pre>`}`;
    for (const table of r.tables || [])
        if (table.sample?.length) card.insertAdjacentHTML("beforeend", tableHtml({ ...table, rows: table.sample }) +
            (table.count > table.sample.length ? `<div class="muted">… ${table.count} rows in all</div>` : ""));
    if (r.view) card.insertAdjacentHTML("beforeend", viewHtml(r.view));
    if (r.plan) card.insertAdjacentHTML("beforeend", answerTables(r.plan).answer.map(tableHtml).join(""));
    const buttons = document.createElement("div");
    buttons.className = "buttons";
    if (r.line) buttons.append(button(`Go to line ${r.line}`, () => goToLine(r.line)));
    if (buttons.children.length) card.append(buttons);
    return card;
}

const VIEW_ROWS = 100;
function viewHtml(view) {
    const t = viewTable(view);
    return (t.rows.length ? tableHtml({ ...t, rows: t.rows.slice(0, VIEW_ROWS) }) : "") +
        (t.rows.length > VIEW_ROWS ? `<div class="muted">… ${t.rows.length} rows in all</div>` : "") +
        t.notes.map((n) => `<div class="muted">${escape(n)}</div>`).join("");
}

// While a model is solved: the last result goes at once, so that it isn't taken for the new one.
function runningCard() {
    const card = document.createElement("div");
    card.className = "card";
    card.innerHTML = "<h3>Running…</h3>";
    return card;
}

// Under the title of a plan, once others as good were looked for: what is known of them.
function otherPlans(run) {
    const n = run.found?.length ?? 1, best = run.result.objective ? "best plan" : "plan";
    const text = run.all ? (n === 1 ? `This is the only ${best}.` : `There are no others: these are all the ${best}s.`)
        : run.noOther === "timeout" ? "No other was found in time; there may be one." : run.noOther ?? "";
    return text && `<div class="note">${escape(text)}</div>`;
}

// By the title: the plans found so far, one at a time, and the search for another as good.
function planButtons(run) {
    const node = document.createElement("div"), at = run.at ?? 0, last = (run.found?.length ?? 1) - 1;
    node.className = "plan-buttons";
    const add = (text, title, action, disabled) => {
        const b = button(text, action);
        b.className = "small";
        b.title = title;
        b.disabled = disabled;
        node.append(b);
    };
    if (last > 0) {
        add("‹", "The plan before", () => showPlan(run, at - 1), !at || solving);
        add("›", "The next plan", () => showPlan(run, at + 1), at === last || solving);
    }
    if (looking) add("Looking for another…", "Stop stops it", () => {}, true);
    else if (!run.all) add(run.result.objective ? "Another best plan?" : "Another plan?", "Look for a different plan that is as good", () => anotherPlan(run), busy());
    return node;
}

// Its last run with another plan shown, of those found. It is a new object, as the assistant may have been sent the old
// one, with a new time, so that it is sent this one.
function showPlan(run, at, more = {}) {
    const found = more.found ?? run.found, { answer, ms, verdict } = found[at];
    const { judging, verdict: _, noOther, ...rest } = run;
    const next = { ...rest, first: run.first ?? run.time, time: now(), at, ms, result: { ...run.result, answer }, ...(verdict && { verdict }), ...more };
    file.runs = [...file.runs.slice(0, -1), next];
    renderOutput();
    scheduleSave();
    return next;
}

// Another plan as good as those found, for the model as it was run and by the same solver.
async function anotherPlan(run) {
    if (busy() || blockTest?.testing || run !== file.runs.at(-1)) return;
    const f = file, stopper = solverRun = new AbortController(), start = performance.now();
    const found = run.found ?? [{ answer: run.result.answer, ms: run.ms, verdict: run.verdict }];
    solving = looking = true;
    notice("");
    renderOutput();
    let result;
    try {
        result = await solver.another(run.draft, { best: found[0].answer.objectives, plans: found.map((p) => p.answer.values) },
                                      run.solver === "minizinc", stopper.signal);
    } catch (e) {
        result = stopper.signal.aborted ? null : { status: "error", error: `The solver is not reachable: ${e.message}` };
    }
    solverRun = null;
    solving = looking = false;
    if (f !== file) return renderOutput();
    if (!result) {
        notice("Search stopped.");
        return renderOutput();
    }
    const status = result.status === "ok" ? result.answer.status : "error";
    log("another-plan", { solver: run.solver ?? "clpfd", status, found: found.length });
    if (status === "sat") await judged(showPlan(run, found.length, { found: [...found, { answer: result.answer, ms: Math.round(performance.now() - start) }] }));
    else showPlan(run, run.at ?? 0, { found, ...(status === "none" ? { all: true } : { noOther: status === "timeout" ? "timeout" : result.error }) });
}

function resultCard(run) {
    const r = run.result, a = r.answer;
    const card = document.createElement("div");
    const leftOut = r.left_out?.length ? `<div>left out: ${r.left_out.map(escape).join(", ")}</div>` : "";
    const copies = [copiesText(r.tables), unlimitedText(a?.unlimited), fixedText(r.fixed_parts)].filter(Boolean).join("\n");
    const note = copies && `<div class="note">${escape(copies)}</div>`;
    const kind = r.status !== "ok" ? "error" : a?.status || "ok";
    card.className = `card ${kind}`;
    const took = run.ms === undefined ? "" : ` <span class="muted">(${a?.status === "timeout" ? "stopped after" : "finished in"} ${durationText(run.ms)})</span>`;
    const stale = run.draft !== file.draft ? '<span class="muted"> · the model has changed since</span>' : "";
    const buttons = document.createElement("div");
    buttons.className = "buttons";
    if (r.status !== "ok") {
        card.innerHTML = `<h3>The model could not be run${stale}</h3><pre>${escape(r.error)}</pre>`;
        if (r.line) buttons.append(button(`Go to line ${r.line}`, () => goToLine(r.line)));
        if (assistant) buttons.append(button("Ask the assistant to fix it", () => ask(FIX)));
    } else if (a.status === "sat") {
        const goals = objectivesOf(r);
        const objective = goals.length === 1 ? ` · objective ${escape(String(goals[0].value))}` : "";
        const n = r.constraints.length;
        const goal = goals.length > 1 ? goals.map((g, i) => `<div>${i ? "then " : ""}${escape(g.name)}: ${escape(String(g.value))}</div>`).join("")
            : r.objective_text ? `<div>${escape(r.objective_text)}</div>` : "";
        const scope = `<div class="muted">with ${n} constraint${n === 1 ? "" : "s"}${goals.length > 1 ? ` and ${goals.length} ranked objectives` : r.objective ? " and the objective" : ", no objective"}</div>`;
        const { answer, others } = answerTables(a);
        const more = others.length
            ? `<details><summary class="muted">Other tables (${others.map((t) => escape(t.name)).join(", ")})</summary>${others.map(planHtml).join("")}</details>`
            : "";
        const place = run.found?.length > 1 ? ` ${run.at + 1} ${run.all ? `of ${run.found.length}` : `(${run.found.length} found so far)`}` : "";
        card.innerHTML = `<h3>${n || r.objective ? "Best plan" : "Plan"}${place}${objective}${took}${stale}</h3>${otherPlans(run)}${goal}${leftOut}${note}${scope}` + answer.map(planHtml).join("") + more;
    } else if (a.status === "unsat") {
        card.innerHTML = (a.conflict.length
            ? `<h3>No plan: these requirements can't hold together${took}${stale}</h3><ul>${a.conflict.map((c) => `<li>${escape(c)}</li>`).join("")}</ul>` +
              '<div class="muted">That is right if the request has no plan; otherwise one of them forbids too much.</div>'
            : `<h3>No plan, even with no constraint: check the tables${took}${stale}</h3>`) + leftOut + note;
        if (assistant) buttons.append(button("Ask the assistant to fix it", () => ask(FIX)));
    } else {
        const settled = settledText(r);
        card.innerHTML = `<h3>The solver found no answer in time${took}${stale}</h3>${settled && `<div>${escape(settled)}</div>`}` +
            `<div class="muted">${settled ? "There are plans, but the best one isn't known" : "This says nothing about whether there is a plan"}: the model may be too large for the solver, or written in a way that is slow to solve.${!config.minizinc ? "" : run.solver ? " CLP(FD), the other solver above, may do better." : " If it is mostly sums and costs, try HiGHS, the other solver above."}</div>${leftOut}${note}`;
    }
    if (a?.values) card.querySelector("h3").after(planButtons(run));
    if (buttons.children.length) card.append(buttons);
    if (run.judging) card.insertAdjacentHTML("beforeend", '<div class="verdict muted">Checking against the correct answer…</div>');
    if (run.verdict) card.append(verdictNode(run.verdict));
    return card;
}

// The plan's verdict against gold: right (and the best one), or the requirements it breaks.
function verdictNode(v) {
    const node = document.createElement("div");
    node.className = "verdict";
    const kind = v.status !== "ok" || v.right == null ? "unknown" : v.right && v.optimal !== false ? "ok" : "wrong";
    const mark = { ok: "✓", wrong: "✗", unknown: "?" }[kind];
    const broken = v.broken?.length
        ? `<ul>${v.broken.map((b) => `<li>${b.number}. ${escape(b.text)}</li>`).join("")}</ul>` : "";
    node.innerHTML = `<h4>Against the correct answer</h4>` +
        `<div class="${kind}"><span class="mark">${mark}</span>${escape(v.note || v.error || "")}</div>${broken}`;
    return node;
}

function tableHtml(t) {
    const unknown = new Set(t.unknown);
    const cls = (c) => (unknown.has(c) ? ' class="unknown"' : "");
    const head = t.columns.map((c) => `<th${cls(c)}>${escape(c)}</th>`).join("");
    const rows = t.rows.map((r) => `<tr>${r.map((v, i) => `<td${cls(t.columns[i])}>${escape(cellText(v))}</td>`).join("")}</tr>`).join("");
    return `${t.name ? `<div class="muted">${escape(t.name)}</div>` : ""}<table><tr>${head}</tr>${rows}</table>`;
}

// A plan's table, with a button to see it as grids if it can be laid out so (grid.mjs). The choice is kept by the
// table's name, for the next runs.
const asGrid = new Set();
const planTables = new Map();      // the tables of the plan that is shown, by name ("" for the only one)
const gridLabel = (on) => (on ? "View as table" : "View as grid");

function planHtml(t) {
    planTables.set(t.name ?? "", t);
    const grids = gridsOf(t), on = grids.length > 0 && asGrid.has(t.name);
    const buttons = (grids.length ? `<button type="button" class="small view-grid">${gridLabel(on)}</button>` : "") +
        (t.unknown.length ? '<button type="button" class="small copy-text" title="Copy it as shown, in lined-up columns">Copy as text</button>' : "");
    return `<div class="plan-table${on ? " as-grid" : ""}" data-table="${escape(t.name ?? "")}">` +
        (t.name ? `<div class="muted">${escape(t.name)}</div>` : "") + (buttons && `<div class="table-buttons">${buttons}</div>`) +
        `<div class="rows">${tableHtml({ ...t, name: null })}</div><div class="grids">${grids.map(gridHtml).join("")}</div></div>`;
}

function gridHtml(g) {
    const starts = new Set();                   // the first column of each group but the first has a thicker line
    g.groups.reduce((at, { span }) => { starts.add(at); return at + span; }, 0);
    starts.delete(0);
    const cell = (v, i) => {
        const [kind, text, title] = v === null ? ["none", "", "no such row"] : v === true ? ["on", "", "1"] : v === false ? ["off", "", "0"]
            : [v.length ? "filled" : "off", v.map(cellText).join(", "), ""];
        return `<td class="${kind}${starts.has(i) ? " starts" : ""}"${title && ` title="${title}" aria-label="${title}"`}>${escape(text)}</td>`;
    };
    const groups = g.groups.length ? `<tr><th>${escape(g.groupedBy)}</th>${g.groups.map((x, i) => `<th scope="colgroup" colspan="${x.span}"${i ? ' class="starts"' : ""}>${escape(cellText(x.head))}</th>`).join("")}</tr>` : "";
    return `<table class="grid"><caption>${escape(g.title)}</caption>` +
        `<thead>${groups}<tr><th>${escape(g.corner)}</th>${g.across.map((v, i) => `<th scope="col"${starts.has(i) ? ' class="starts"' : ""}>${escape(cellText(v))}</th>`).join("")}</tr></thead>` +
        `<tbody>${g.lines.map((l) => `<tr><th scope="row">${escape(cellText(l.head))}</th>${l.cells.map(cell).join("")}</tr>`).join("")}</tbody></table>`;
}

// The buttons above a plan's table.
function tableButton(event) {
    const at = event.target.closest(".plan-table");
    if (event.target.matches(".copy-text")) return copyTable(at, event.target);
    if (!event.target.matches(".view-grid")) return;
    const name = at.dataset.table || null, on = at.classList.toggle("as-grid");
    if (on) asGrid.add(name); else asGrid.delete(name);
    event.target.textContent = gridLabel(on);
}

// Copies a table as it is shown, as rows or as grids.
async function copyTable(at, button) {
    const t = planTables.get(at.dataset.table);
    const shown = at.classList.contains("as-grid") ? gridsOf(t).map((g) => gridText(g, cellText)).join("\n\n") : rowsText(t, cellText);
    const text = [t.name, shown].filter(Boolean).join("\n");
    try {
        await navigator.clipboard.writeText(`${text}\n`);
        button.textContent = "Copied";
    } catch (e) {
        button.textContent = "Could not copy";
    }
    setTimeout(() => { button.textContent = "Copy as text"; }, 1500);
}

function button(text, onclick) {
    const b = document.createElement("button");
    b.textContent = text;
    b.onclick = onclick;
    return b;
}

const withMiniZinc = () => $("solver").value === "minizinc";

// Whether the model in the editor is known not to read (its last check, of this very text).
const hasError = () => checked?.draft === file.draft && checked.status === "error";
const canSolve = () => !solving && !blockTest?.testing && hasCode(file.draft) && !hasError();

function updateControls() {
    const replying = controller !== null;
    $("send").classList.toggle("stop", replying);
    $("send").title = replying ? "Stop the reply" : "Send (Enter)";
    $("send").setAttribute("aria-label", replying ? "Stop" : "Send");
    const stoppable = solving && solverRun !== null;
    $("solve").disabled = !stoppable && !canSolve();
    $("solve").classList.toggle("stop", stoppable);
    $("solve").title = stoppable ? "Stop the run (after a minute it stops by itself)" : hasError() ? "Fix the model's error first (below the editor)"
        : `Run the model: translated into Prolog and solved with ${withMiniZinc() ? "HiGHS, through MiniZinc" : "CLP(FD)"} (Ctrl+Enter)`;
    $("solver").disabled = solving;
    $("write-model").disabled = busy() || !!file.review || !file.draft.trim();
    const step = firstStep();
    $("several").hidden = step !== "tables";
    $("understand").hidden = $("several").hidden;
    $("several").disabled = $("understand").disabled = $("write-model").disabled;
    $("write-model").textContent = step === "tables" ? "Propose the tables for this problem" : step === "model" ? "Write the rest of the model" : "Write the model for this problem";
    const understood = understanding(file.messages, file.draft) && file.messages.at(-1).role === "assistant";
    $("next-step").hidden = !file.messages.length || (step !== "model" && !understood) || !!file.review || busy();
    $("next-note").textContent = understood ? "Check it: it is often right, but not always. Answer the open points or say what is wrong here, or put it in the request, in the editor. Then:"
        : "These are the tables. If something is wrong, correct them in the editor or say here what to change. Then:";
    $("write-rest").textContent = understood ? "Propose the tables for this problem" : "Write the rest of the model";
    $("write-model").title = file.draft.trim() ? (step === "tables" ? "The tables first, for you to correct; then the rest of the model" : `Sends: ${step ? STEPS[step].shown : WRITE}`) : "Write the problem in the editor first, in comments (# ...), or open an example";
    $("toggle-code").setAttribute("aria-pressed", String(hasCode(file.draft)));
    $("toggle-code").title = hasCode(file.draft) ? "Leave the request only (the code out)" : "Put the reference model under the request";
    testButton.disabled = solving || !hasCode(file.draft);
    testButton.textContent = blockTest?.testing ? "Stop test" : "Test block";
    $("solve").textContent = stoppable ? "Stop\u00a0\u00a0\u25a0" : solving ? "Checking…" : "Run\u00a0\u00a0\u25b6";
    $("clear-model").disabled = !!file.review;
    $("clear-model").title = file.review ? "Keep or discard the proposal first" : "Clear the model (Ctrl+Z undoes it)";
}

// --- the assistant ---------------------------------------------------------------------------

function setPanel(open) {
    if (open) assistantPanel.open();
    else assistantPanel.fold();
}

let streaming = null;              // the assistant message being received

// What the assistant is to write next: "tables" (only the request so far), "model" (the tables are
// there, and nothing else), or null (more than that).
const firstStep = () => (!hasCode(file.draft) ? "tables" : tablesOnly(file.draft) ? "model" : null);

function renderMessages() {
    $("welcome").hidden = file.messages.length > 0;
    $("messages").querySelectorAll(".msg").forEach((n) => n.remove());
    for (const m of file.messages) $("messages").append(messageNode(m));
    $("messages").append($("next-step"));      // always last
    updateControls();
    const box = $("messages");
    box.scrollTop = box.scrollHeight;
}

function messageNode(m) {
    const node = document.createElement("div");
    node.className = `msg ${m.role}`;
    if (m.role === "vote") {
        node.append(voteCard(m));
        return node;
    }
    if (m.auto) {                               // sent by the page: the second look, or tables to fix
        node.className = "msg auto";
        node.textContent = m.auto === "tables" ? "Its tables do not read. It tries again…" : m.auto === "look" ? "The model runs. The assistant checks it once more against the request…"
                                             : "Its correction does not read. It tries again…";
        node.title = m.content;
    } else if (m.role === "user") {
        const bubble = document.createElement("div");
        bubble.className = "bubble";
        bubble.textContent = m.shown ?? m.content;
        node.append(bubble);
        const sent = [m.request != null && "the request", m.model != null && "the model" + (m.edits ? ` (you ${m.edits})` : ""),
                      m.checkError && "its error", m.run && "the last solve"].filter(Boolean);
        if (sent.length) node.insertAdjacentHTML("beforeend", `<div class="meta" style="text-align:right">sent with ${sent.join(", ")}</div>`);
    } else {
        fillAssistant(node, m);
        if (m.proposal) node.append(proposalCard(m));
    }
    return node;
}

function fillAssistant(node, m) {
    const { html, codes } = render(saysRight(m.content) ? "Checked again: it found nothing to change." : m.content);
    const bubble = document.createElement("div");
    bubble.className = "bubble";
    bubble.innerHTML = html || (m.error ? "" : '<p class="muted typing"></p>');
    if (m === streaming) bubble.lastElementChild?.classList.add("typing");
    // with a proposal, the reply's code is folded: the proposal below is its last version of each block
    if (m.proposal && m !== streaming)
        bubble.querySelectorAll("pre[data-code]").forEach((pre) => {
            if (!isModel(codes[Number(pre.dataset.code)])) return;
            const details = document.createElement("details");
            details.className = "drafts";
            details.innerHTML = "<summary>blocks in the reply (the proposal below has their last versions)</summary>";
            pre.replaceWith(details);
            details.append(pre);
        });
    node.replaceChildren(bubble);
    const meta = [];
    if (m.error) meta.push(`<span style="color:var(--danger)">${escape(m.error)}</span>`);
    if (m.stopped) meta.push("stopped");
    if (m.note) meta.push(m.note);
    if (m.model && m !== streaming) meta.push(escape(m.model) + (m.stats?.seconds ? `, ${m.stats.seconds.toFixed(0)} s` : ""));
    if (meta.length) node.insertAdjacentHTML("beforeend", `<div class="meta">${meta.join(" · ")}</div>`);
}

// A reply's proposal: its blocks (new, or changing those in the model), its test, and, while it is
// reviewed in the editor, Keep all and Discard all.
const OUTCOME = { kept: "kept", partly: "partly kept", discarded: "discarded" };

function proposalCard(m) {
    const p = m.proposal;
    const reviewing = file.review?.message === m.time && editor.reviewing();
    const card = document.createElement("div");
    card.className = "proposal" + (reviewing ? " reviewing" : m.outcome === "discarded" ? " superseded"
                                   : m.applied ? " applied" : m.superseded ? " superseded" : "");
    const state = reviewing ? " · in the editor" : m.outcome ? ` · ${OUTCOME[m.outcome]}`
                : m.applied ? " · applied" : m.superseded ? " · superseded" : "";
    const what = (b) => b.status === "changed" ? `<li class="changed">changes ${escape(b.key)}</li>`
        : b.status === "adds-columns" ? `<li class="changed">adds ${b.columns.map(escape).join(", ")} to ${escape(b.key)}</li>`
        : b.status === "renamed" ? `<li class="changed">renames ${escape(b.from)} to ${escape(b.key)}</li>`
        : b.status === "removed" ? `<li class="removed">removes ${escape(b.key)}</li>`
        : `<li>${escape(b.key)}</li>`;
    card.innerHTML = `<h4>Proposal${!p.whole ? "" : p.blocksOnly ? "" : tablesOnly(p.text) ? " · the tables" : " · the whole model"}${state}</h4><ul>${p.blocks.map(what).join("")}</ul>` +
                     (reviewing ? '<div class="muted">In the editor: Keep or Discard each change (in red the model\'s lines, in green the proposed ones), or all of them here.</div>' : "");
    const shown = (p.shown ?? p.text).trim();
    if (!reviewing && shown) {
        const details = document.createElement("details");
        details.innerHTML = `<summary class="muted">the proposed blocks</summary><pre><code>${escape(shown)}</code></pre>`;
        card.append(details);
    }
    if (m.corrections?.length) {
        const n = m.corrections.length, details = document.createElement("details");
        details.className = "corrections";
        details.innerHTML = `<summary class="muted">corrected in ${n} ${n === 1 ? "place" : "places"}: not tablemate, but clear</summary>` +
            m.corrections.map((c) => `<pre><code><del>${escape(c.old)}</del>\n<ins>${escape(c.new)}</ins></code></pre>`).join("");
        card.append(details);
    }
    const test = document.createElement("div");
    if (m.testing) {
        test.className = "test muted";
        test.textContent = "Testing…";
    } else if (m.test) {
        const t = m.test;
        const warn = t.status === "ok" && (t.plans === "none" || t.rules_out === false);
        test.className = `test ${t.status !== "ok" ? "error" : warn ? "notice" : "ok"}`;
        test.textContent = testText(t);
        for (const table of t.tables || [])
            if (table.sample?.length) test.insertAdjacentHTML("beforeend", tableHtml({ ...table, rows: table.sample }) +
                (table.count > table.sample.length ? `<div class="muted">… ${table.count} rows in all</div>` : ""));
        if (t.plan) test.insertAdjacentHTML("beforeend", answerTables(t.plan).answer.map(tableHtml).join(""));
    }
    card.append(test);
    if (m === streaming) return card;
    const buttons = document.createElement("div");
    buttons.className = "buttons";
    if (reviewing) {
        const keep = button("Keep all", () => editor.settle("keep"));
        keep.className = "primary";
        keep.title = p.whole ? "The model becomes this one" : "Keep every change still undecided";
        buttons.append(keep, button("Discard all", () => editor.settle("discard")));
        if (m.test && m.test.status !== "ok") {
            const fix = button("Discard and ask for a fix", async () => { await editor.settle("discard"); ask(FIX); });
            fix.disabled = busy();
            buttons.append(fix);
        }
    } else if (!m.applied && !m.superseded && !file.review) {
        // a proposal not kept (discarded, or from before reviews): it can be reviewed again
        const again = button("Review in the editor", () => startReview(m) && testProposal(m));
        again.disabled = busy();
        again.title = "Show it in the editor again, each change with Keep and Discard";
        buttons.append(again);
    }
    if (buttons.children.length) card.append(buttons);
    return card;
}

function currentModel() {
    return $("model").value;
}

// What the assistant hasn't seen yet goes with the message: the model (with its request, and what the
// user changed in it), its error (once), and the last solve.
async function withContext(m) {
    if (file.draft.trim() && checked?.draft !== file.draft) await check();
    const seen = file.seen;
    if (file.draft !== seen.model) {
        m.model = file.draft;
        if (seen.model != null) {
            const edits = describeChanges(changes(seen.known ?? seen.model, file.draft));
            if (edits) m.edits = edits;
        }
        seen.model = seen.known = file.draft;
    }
    if (checked?.draft === file.draft && checked.status === "error" && checked.error !== seen.error) m.checkError = seen.error = checked.error;
    const run = file.runs.at(-1);
    if (run && run.time !== seen.run && !run.judging) {
        m.run = { result: run.result, verdict: run.verdict };
        seen.run = run.time;
    }
}

function ask(text, step) {
    if (!assistant) return;
    setPanel(true);
    send(text, step);
}

// The next step of a model: its tables, then the rest (tables-first.mjs), or all that is missing.
function askNext() {
    const step = firstStep();
    ask(step ? STEPS[step].shown : WRITE, step);
}

// step: "understand", "tables" or "model" when a button sends it (understanding.mjs, tables-first.mjs).
async function send(text, step) {
    text = text.trim();
    if (!text || busy()) return;
    if (file.review) {
        notice(REVIEW_FIRST);
        return;
    }
    const model = currentModel();
    if (!model) {
        notice("Choose a model for the assistant first.");
        return;
    }
    $("input").value = "";
    autosize();
    const m = { role: "user", content: text, time: now() };
    if (step) m.step = step;
    if (step ? step === "understand" : understanding(file.messages, file.draft)) {
        const request = uncommented(splitRequest(file.draft).request);
        if (step || request !== file.messages.findLast((p) => p.asked != null)?.asked) m.asked = request;
    } else if (!step && deciding(file.messages, file.draft)) m.deciding = true;
    await withContext(m);
    file.messages.push(m);
    log("ask", { chars: text.length, request: m.request != null, model: m.model != null, edits: m.edits || null,
                 checkError: m.checkError != null, run: m.run != null });
    await reply(model);
}

// The assistant's answer to the chat of f, as it comes; controller is the caller's.
async function receive(f, model) {
    const messages = understanding(f.messages, f.draft) ? understandingMessages(f.messages) : llmMessages(f, config.language);
    const m = { role: "assistant", content: "", model, time: now() };
    f.messages.push(m);
    streaming = m;
    renderMessages();
    const node = [...$("messages").querySelectorAll(".msg")].at(-1);
    try {
        for await (const piece of llm.chat(model, messages, controller.signal)) {
            if (piece.content) {
                m.content += piece.content;
                fillAssistant(node, m);
                $("messages").scrollTop = $("messages").scrollHeight;
            }
            if (piece.done) m.stats = piece.stats;
        }
    } catch (e) {
        if (e.name === "AbortError") m.stopped = true;
        else m.error = e.message;
    }
    if (streaming === m) streaming = null;
    if (f === file) log("reply", { model, chars: m.content.length, ...(m.stats || {}), stopped: !!m.stopped, error: m.error || null });
    return m;
}

async function reply(model) {
    const f = file, own = controller = new AbortController();
    let m = await receive(f, model);
    if (f === file) {
        const codes = understanding(f.messages, f.draft) ? [] : render(m.content).codes.filter(isModel);
        const tables = f.messages.at(-2)?.step === "tables";
        if (codes.length && !m.stopped) propose(m, compare(f.draft, tables ? tablesOf(codes) : proposalOf(codes)));
        // tables alone are tested, and sent back if they don't read; a whole model is tested and
        // looked at again; then either is reviewed
        const whole = m.proposal?.whole;
        await correctProposal(f, m);
        if (whole && m.proposal && tablesOnly(applied(f.draft, m.proposal))) m = await fixTables(f, m, model, own.signal);
        else if (whole && m.proposal) m = await lookAgain(f, m, model, own.signal);
    }
    if (controller === own) controller = null;
    if (f !== file) {                           // another model was opened meanwhile
        updateControls();
        f.updated = now();
        await store.save(f).catch(() => {});
        return;
    }
    renderMessages();
    // what it understood is read from its start, where the open points are
    if (understanding(f.messages, f.draft)) $("messages").scrollTop = [...$("messages").querySelectorAll(".msg.assistant")].at(-1).offsetTop - $("messages").offsetTop;
    await save();
    if (m.proposal && f === file) {
        startReview(m);
        if (!m.test) await testProposal(m);
    }
}

// --- several models (voting.mjs) ---

// Models of the request, each in a conversation of its own, until enough agree; its message, with a role
// of its own, is not part of what the assistant sees. HiGHS solves them if it is there, as in the trial.
async function askSeveral() {
    const model = currentModel(), request = uncommented(splitRequest(file.draft).request);
    if (busy() || file.review || firstStep() !== "tables" || !request.trim()) return;
    if (!model) return notice("Choose a model for the assistant first.");
    const f = file, own = controller = new AbortController();
    const m = voting = { role: "vote", time: now(), model, request, attempts: [] };
    f.messages.push(m);
    renderMessages();
    log("vote", { model });
    const started = Date.now();
    const out = await vote(m.attempts, config.language, request, {
        say: async (messages) => {
            let content = "";
            try {
                for await (const piece of llm.chat(model, messages, own.signal)) content += piece.content ?? "";
            } catch (e) {
                return e.name === "AbortError" ? { content, stopped: true } : { content, error: e.message };
            }
            return { content };
        },
        check: (text) => solver.check(text),
        solve: (text) => (config.minizinc ? solver.solveMiniZinc(text, own.signal) : solver.solve(text, own.signal)),
        changed: () => {
            if (f !== file) return;
            renderMessages();
            if (!m.attempts.at(-1).state) scheduleSave();
        },
    });
    if (out.stopped) m.stopped = true;
    if (out.error) m.error = out.error;
    m.seconds = Math.round((Date.now() - started) / 1000);
    if (voting === m) voting = null;
    if (controller === own) controller = null;
    if (f !== file) {                           // another model was opened meanwhile
        updateControls();
        f.updated = now();
        await store.save(f).catch(() => {});
        return;
    }
    log("voted", { attempts: m.attempts.length, groups: tally(m.attempts).map((g) => g.attempts.length), seconds: m.seconds, stopped: !!m.stopped });
    renderMessages();
    await save();
}

const STATE = { tables: "deciding its tables…", model: "writing the model…", fixing: "correcting it…", solving: "solving it…" };

// The vote in the chat: a line for each attempt while it runs, then the attempts by answer.
function voteCard(m) {
    const card = document.createElement("div"), running = m === voting;
    card.className = "proposal vote";
    const note = running ? `Until ${ENOUGH} agree, ${MOST} at most. Stop keeps what there is.`
        : [m.request !== uncommented(splitRequest(file.draft).request) && "the request has changed since", m.stopped && "stopped",
           m.model, m.seconds && `${m.seconds} s`].filter(Boolean).join(" · ");
    card.innerHTML = `<h4>${running ? "Several models of the request" : escape(verdictOf(m.attempts))}</h4>` +
        (m.error ? `<div class="test error">${escape(m.error)}</div>` : "");
    const line = (count, text, title, places) => {
        const row = document.createElement("div");
        row.className = "vote-row";
        row.innerHTML = `<span class="count">${count}</span><span class="answer"${title ? ` title="${escape(title)}"` : ""}>${escape(text)}</span>`;
        if (places) {
            const on = compared?.vote === m && compared.places.includes(places[0]);
            const show = button(on ? "Hide" : "Show", () => toggleCompared(m, places[0]));
            show.title = "Its plan and its constraints, below the editor: two side by side";
            show.setAttribute("aria-pressed", String(on));
            row.append(show);
            if (!running) row.append(useButton(m, places[0]));
        }
        card.append(row);
    };
    if (running) m.attempts.forEach((a, i) => line(`${i + 1}`, a.state ? STATE[a.state] : answerText(a), a.failed));
    else {
        const { length: n } = m.attempts;
        for (const { attempts: places } of tally(m.attempts)) line(`${places.length} of ${n}`, answerText(m.attempts[places[0]]), "", places);
        m.attempts.forEach((a, i) => { if (a.failed || a.result?.answer?.status === "timeout") line("–", `attempt ${i + 1}: ${answerText(a)}`, a.failed); });
    }
    card.insertAdjacentHTML("beforeend", `<div class="meta">${escape(note)}</div>`);
    if (!running && firstStep() === "tables" && !file.review && m === file.messages.at(-1)) {
        const buttons = document.createElement("div");
        buttons.className = "buttons";
        for (const [text, action] of [["Ask for several again", askSeveral], ["Propose the tables instead", askNext]]) {
            const b = button(text, action);
            b.disabled = busy();
            buttons.append(b);
        }
        card.append(buttons);
    }
    return card;
}

function useButton(m, place) {
    const use = button("Use this one", () => useAttempt(m, place));
    use.disabled = busy() || !!file.review;
    use.title = "Put this model in the editor, to keep or discard block by block";
    return use;
}

function toggleCompared(m, place) {
    const places = compared?.vote === m ? compared.places : [];
    const next = places.includes(place) ? places.filter((p) => p !== place) : [...places.slice(-1), place];
    compared = next.length ? { vote: m, places: next } : null;
    shown = compared ? "vote" : null;
    renderOutput();
    renderMessages();
}

// Two models of a vote side by side: the answer, what is certain of it, the plan, and what each requires.
function comparisonCard() {
    const { vote: m, places } = compared, card = document.createElement("div");
    card.className = "card";
    for (const place of places) {
        const a = m.attempts[place], r = a.result, side = document.createElement("div");
        const same = tally(m.attempts).find((g) => g.attempts.includes(place)).attempts.length;
        const facts = factsOf(a), { status, conflict = [] } = r.answer;
        const tables = status === "sat" ? answerTables(r.answer) : { answer: [], others: [] };
        const names = (list) => `<ul>${list.map((c) => `<li>${escape(c)}</li>`).join("")}</ul>`;
        side.innerHTML = `<h3>${escape(answerText(a))} <span class="muted">· ${same} of ${m.attempts.length} models</span></h3>` +
            (facts && `<div class="note">${escape(facts)}</div>`) +
            (conflict.length ? `<div class="muted">These can't hold together</div>${names(conflict)}` : "") +
            `<div class="muted">It requires</div>${r.constraints.length ? names(r.constraints) : "<p>nothing: it has no constraint</p>"}` +
            tables.answer.map(tableHtml).join("") +
            (tables.others.length ? `<details><summary class="muted">Other tables (${tables.others.map((t) => escape(t.name)).join(", ")})</summary>${tables.others.map(tableHtml).join("")}</details>` : "") +
            `<details><summary class="muted">The model</summary><pre><code>${escape(a.model)}</code></pre></details>`;
        const buttons = document.createElement("div");
        buttons.className = "buttons";
        buttons.append(useButton(m, place));
        side.append(buttons);
        card.append(side);
    }
    return card;
}

// An attempt's model as the assistant's proposal, tested and reviewed in the editor as any other: to the
// assistant, it is what it wrote when asked for the model.
async function useAttempt(m, place) {
    if (busy()) return;
    if (file.review) return notice(REVIEW_FIRST);
    const f = file, { model } = m.attempts[place], proposal = compare(f.draft, model);
    if (!proposal.blocks.length) return notice("This is the model in the editor: nothing to change.");
    const said = { role: "user", content: WRITE, shown: `Use the model with ${answerText(m.attempts[place])}.`, time: now() };
    await withContext(said);
    if (f !== file || busy()) return;
    const reply = { role: "assistant", content: `\`\`\`tablemate\n${model}\n\`\`\``, model: m.model, time: new Date(Date.now() + 1).toISOString() };
    f.messages.push(said, reply);
    log("use-attempt", { place });
    propose(reply, proposal);
    if (shown === "vote") shown = null;
    renderOutput();
    renderMessages();
    await save();
    if (f !== file) return;
    startReview(reply);
    await testProposal(reply);
}

function propose(m, proposal) {
    if (!proposal.blocks.length) return;
    for (const other of file.messages) if (other !== m && other.proposal && !other.applied) other.superseded = true;
    m.proposal = proposal;
    log("proposal", { blocks: proposal.blocks.map((b) => `${b.key} (${b.status})`) });
}

// The text of a model with a proposal in it, without the proposal's slips that have one possible meaning
// (src/correct.pl), and the lines corrected: {text, lines}; or null, if there are none.
async function correctedModel(f, text) {
    const r = await solver.check(text).catch(() => null);
    const fixed = corrections(f.draft, text, r?.corrected);
    if (fixed) log("correct", { lines: fixed.lines.length });
    return fixed;
}

// The proposal of m corrected, before its test and its review.
async function correctProposal(f, m) {
    if (!m.proposal) return;
    const { whole } = m.proposal;
    const fixed = await correctedModel(f, applied(f.draft, m.proposal));
    if (!fixed || f !== file) return;
    const proposal = compare(f.draft, fixed.text);
    if (!proposal.blocks.length) {
        delete m.proposal;
        m.note = "this is the model in the editor: nothing to change";
        return;
    }
    m.proposal = whole ? proposal : { ...proposal, blocksOnly: true };
    m.corrections = fixed.lines;
}

// The tables proposed in m, sent back with their errors if they don't read, twice at most; gives
// the message with the proposal to review: the first tables that read, or else the last ones.
async function fixTables(f, m, model, signal) {
    for (let i = 0; ; i++) {
        await testProposal(m, signal);
        if (i === 2 || f !== file || signal.aborted || m.test?.status !== "error" || !m.test.block) return m;
        const errors = placed(m.test.raw, applied(f.draft, m.proposal));
        f.messages.push({ role: "user", content: correctedText(m.corrections) + unreadTables(errors), auto: "tables", time: now() });
        const next = await receive(f, model);
        const codes = render(next.content).codes.filter(isModel);
        if (f !== file || next.stopped || next.error || !codes.length) return m;
        propose(next, compare(f.draft, tablesOf(codes)));
        if (!next.proposal) return m;
        await correctProposal(f, next);
        if (!next.proposal) return next;
        m = next;
    }
}

// The assistant's second look at the whole model it proposes in m, if it runs (second-look.mjs);
// gives the message with the proposal to review: m, or the one that corrects it.
async function lookAgain(f, m, model, signal) {
    const proposed = applied(f.draft, m.proposal);
    await testProposal(m, signal);
    if (f !== file || signal.aborted || m.test?.status !== "ok") return m;
    const say = (content, kind) => {
        f.messages.push({ role: "user", content, auto: kind, time: now() });
        return receive(f, model);
    };
    const test = async (text) => {
        const fixed = await correctedModel(f, text), now = fixed?.text ?? text;
        const t = await tested(now, compare(f.draft, now).blocks, signal);
        return signal.aborted ? null : { ...t, text: now, corrections: fixed?.lines };
    };
    const { outcome, text, test: t, reply: last, corrections: lines } = await secondLook(proposed, say, test, m.corrections, factsText(m.test));
    if (f !== file) return m;
    log("look", { outcome });
    if (outcome === "unread") f.messages.at(-1).note = "no correction that reads: the proposal stays as it was";
    if (outcome !== "corrected") return m;
    m.superseded = true;
    propose(last, compare(f.draft, text));
    if (lines) last.corrections = lines;
    if (last.proposal) last.test = t;
    else last.note = "this is the model in the editor: nothing to change";
    return last;
}

// What a proposal does to the plans, and whether the model reads with it (web/piece.py).
async function tested(text, blocks, signal) {
    let t;
    try {
        t = await solver.test(text, blocks.filter((b) => b.status !== "removed").map(({ kind, label }) => ({ kind, label })), signal);
    } catch (e) {
        t = { status: "error", error: `the test could not run: ${e.message}` };
    }
    log("test", { status: t.status, plans: t.plans ?? null, rules_out: t.rules_out ?? null, error: t.error || null });
    return t;
}

async function testProposal(m, signal) {
    m.testing = true;
    renderMessages();
    const f = file, merged = m.proposed ?? applied(f.draft, m.proposal);
    const t = await tested(merged, m.proposal.blocks, signal);
    delete m.testing;
    if (!signal?.aborted) {
        m.test = t;
        const line = t.line ?? Number(t.error?.match(/^line (\d+):/)?.[1] ?? 0);
        if (t.status !== "ok" && line) {
            t.raw = t.error;                    // with its lines, for the assistant (fixTables)
            t.block = blockAt(merged, line);
            t.error = t.error.replace(/^line \d+: /, "");
        }
    }
    if (f !== file) return;
    renderMessages();
    await save();
}

function stop() {
    controller?.abort();
}

// The proposal in the editor, each change against the model with Keep and Discard (editor.mjs);
// settled() records what was kept once every change is decided.
function startReview(m) {
    if (busy() || file.review) return false;
    const original = file.draft;
    m.proposed = applied(original, m.proposal);
    delete m.outcome;
    file.review = { original, message: m.time };
    file.draft = m.proposed;
    editor.review(m.proposed, reviewChanges(original, m.proposed), (text) => settled(m, text));
    log("review", { blocks: m.proposal.blocks.length, whole: !!m.proposal.whole });
    check();
    renderMessages();
    scheduleSave();
    return true;
}

const REVIEW_FIRST = "Keep or discard the proposal in the editor first.";

async function settled(m, text) {
    const { original } = file.review ?? {};
    file.review = null;
    if ($("notice").textContent === REVIEW_FIRST) notice("");
    file.draft = text;
    const same = (a, b) => !describeChanges(changes(a ?? "", b));
    m.outcome = same(m.proposed, text) ? "kept" : same(original, text) ? "discarded" : "partly";
    m.applied = m.outcome !== "discarded";
    if (m.applied) {
        // what the assistant now takes the model to be: its proposal in it (what the user changed
        // from there goes with the next message as their edits)
        file.seen.known = m.proposal.whole ? m.proposed : merge(file.seen.known ?? file.seen.model ?? "", m.proposal.text).text;
        if (file.seen.model != null) file.seen.model = m.proposed;
    }
    const { added, removed, changed } = changes(original ?? "", text);
    log("keep", { outcome: m.outcome, changed, added, removed, whole: !!m.proposal.whole, tested: m.test?.status ?? null });
    check();
    renderMessages();
    await save();
}

// --- the editor ------------------------------------------------------------------------------

function scheduleCheck() {
    clearTimeout(checkTimer);
    checkTimer = setTimeout(check, 700);
}

async function check() {
    clearTimeout(checkTimer);
    const text = file.draft;
    const box = $("check");
    updateControls();
    if (!hasCode(text)) {
        // empty, or the request alone: nothing to read yet
        checked = null;
        editor.mark(null);              // the line of an old error is gone with it
        box.className = "check muted";
        box.textContent = text.trim() ? "Only comments so far: the model's blocks go below them." : "empty";
        return;
    }
    let r;
    try {
        r = await solver.check(text);
    } catch (e) {
        box.className = "check error";
        box.textContent = `The solver is not reachable: ${e.message}`;
        return;
    }
    if (text !== file.draft) return;            // edited meanwhile: a newer check follows
    checked = { draft: text, status: r.status, error: r.error || null };
    updateControls();
    editor.mark(r.status !== "ok" && r.line ? { line: r.line, kind: "error" } : null);
    if (r.status === "ok") {
        const n = (k, w) => `${k} ${w}${k === 1 ? "" : "s"}`;
        box.className = "check ok";
        box.textContent = `Reads correctly: ${n(r.tables.length, "table")}, ${n(r.constraints.length, "constraint")}` +
                          (r.goals?.length > 1 ? `, ${r.goals.join(" then ")}` : r.objective ? ", an objective" : "") + (r.left_out?.length ? `; left out: ${r.left_out.join(", ")}` : "");
        const copies = [copiesText(r.tables), fixedText(r.fixed_parts)].filter(Boolean).join("\n");
        if (copies) {
            const note = document.createElement("div");
            note.className = "note";
            note.textContent = copies;
            box.append(note);
        }
    } else {
        box.className = "check error";
        const message = document.createElement("span");
        message.textContent = r.error;
        if (r.line) {
            message.title = "Go to the line";
            message.onclick = () => goToLine(r.line);
        }
        box.replaceChildren(message);
        if (assistant) box.append(button("Ask the assistant to fix it", () => ask(FIX)));
    }
    const summary = r.status === "ok" ? "ok" : r.error;
    if (summary !== lastCheck) {
        log("check", { status: r.status, error: r.error || null });
        scheduleSave();
    }
    lastCheck = summary;
}

function goToLine(line) {
    editor.goToLine(line);
}

async function solve() {
    if (!canSolve()) return;
    solving = true;
    shown = "running";
    blockTest = null;
    notice("");
    const f = file, stopper = solverRun = new AbortController();
    renderOutput();
    const draft = file.draft, minizinc = withMiniZinc();
    const start = performance.now();
    let result;
    try {
        result = await (minizinc ? solver.solveMiniZinc(draft, stopper.signal) : solver.solve(draft, stopper.signal));
    } catch (e) {
        if (stopper.signal.aborted) {
            solving = false;
            solverRun = null;
            if (f === file) notice("Run stopped.");
            if (shown === "running") shown = null;
            renderOutput();
            return;
        }
        result = { status: "error", error: `The solver is not reachable: ${e.message}`, line: null };
    }
    solverRun = null;
    const run = { draft, result, time: now(), ms: Math.round(performance.now() - start), ...(minizinc && { solver: "minizinc" }) };
    file.runs = [...file.runs.slice(-19), run];
    if (shown === "running") shown = "run";
    log("solve", { solver: minizinc ? "minizinc" : "clpfd", status: result.status, answer: result.answer?.status || null, error: result.error || null });
    await judged(run);
}

// The plan of the last run against the example's correct answer, if it has one; then it is saved.
async function judged(run) {
    const { result } = run;
    if (file.source && judge.available !== false && result.status === "ok" && result.answer?.status !== "timeout") {
        solving = run.judging = true;
        renderOutput();
        try {
            run.verdict = await judge.verdict(result.answer, file.source.domain, file.source.id);
        } catch (e) {
            run.verdict = { status: "error", error: `the judge is not reachable: ${e.message}` };
        }
        delete run.judging;
        if (run.found) run.found[run.at].verdict = run.verdict;
        log("judge", { status: run.verdict.status, right: run.verdict.right ?? null, optimal: run.verdict.optimal ?? null });
    }
    solving = false;
    renderOutput();
    await save();
}

// Another model in the editor, with a history of its own (Ctrl+Z doesn't bring back the last one).
function setDraft(text) {
    editor.open(text);
}

// An edit in the editor: the model is checked and saved.
function edited(text) {
    if (text === file.draft) return;
    file.draft = text;
    scheduleCheck();
    scheduleSave();
    updateControls();
}

// --- start -----------------------------------------------------------------------------------

function autosize() {
    const input = $("input");
    input.style.height = "auto";
    input.style.height = `${input.scrollHeight + 2}px`;
}

// The assistant is offered only when a local LLM answers (Ollama, through the server).
async function loadModels() {
    let data;
    try {
        data = await llm.models();
    } catch (e) {
        data = { models: [], error: e.message };
    }
    llmModels = data.models;
    assistant = data.models.length > 0;
    $("assistant").hidden = !assistant;
    $("app").classList.toggle("no-assistant", !assistant);
    if (!assistant) return;
    const saved = localStorage.getItem(MODEL_KEY);
    $("model").replaceChildren(new Option("choose a model", ""), ...data.models.map((name) => new Option(name, name)));
    if (data.models.includes(saved)) $("model").value = saved;
}

// Copies a text, and shows it on the button for a moment.
async function copy(buttonEl, text) {
    try {
        await navigator.clipboard.writeText(text);
    } catch (e) {
        return notice(`Could not copy: ${e.message}`);
    }
    buttonEl.innerHTML = CHECK;
    buttonEl.classList.add("done");
    setTimeout(() => { buttonEl.innerHTML = COPY; buttonEl.classList.remove("done"); }, 1200);
}

async function main() {
    testButton.className = "block-action";
    testButton.title = "Test the block at the cursor (the shaded one): does it read, does a plan still meet every block, and does a constraint rule out any plan the others allow";
    testButton.onmousedown = (e) => e.preventDefault();      // the cursor, and so the block, stays
    testButton.onclick = () => (blockTest?.testing ? stopSolver() : testBlock());
    editor = createEditor($("draft"), {
        placeholder: "Describe the problem in # comments (or pick an example on the left), then write its TABLE blocks, a CONSTRAINT for each requirement, and an OBJECTIVE.",
        onChange: edited,
        onHistory: ({ undo, redo }) => { $("undo").disabled = !undo; $("redo").disabled = !redo; },
        keys: { "Mod-Enter": solve },
        blockAction: testButton,
    });
    editor.view.contentDOM.addEventListener("blur", () => log("edit", { chars: file.draft.length }));
    requestAnimationFrame(() => requestAnimationFrame(() => $("app").classList.add("animate")));   // folding slides, from now on
    $("sidebar-toggle").innerHTML = LEFT_PANEL;
    $("assistant-toggle").innerHTML = RIGHT_PANEL;
    sidebar = createPanel({ app: $("app"), panel: $("sidebar"), content: $("sidebar-content"), toggle: $("sidebar-toggle"),
                            resizer: $("sidebar-resizer"), name: "sidebar", side: "left", min: 200, max: 480 });
    assistantPanel = createPanel({ app: $("app"), panel: $("assistant"), content: $("assistant-content"), toggle: $("assistant-toggle"),
                                   resizer: $("assistant-resizer"), name: "assistant", side: "right", min: 300, max: 760,
                                   onChange: (open) => open && $("input").focus() });
    for (const [id, icon] of [["undo", UNDO], ["redo", REDO], ["toggle-code", CODE], ["copy-model", COPY], ["clear-model", ERASE]]) $(id).innerHTML = icon;
    $("undo").onclick = () => editor.undo();
    $("redo").onclick = () => editor.redo();
    $("toggle-code").onclick = toggleCode;
    $("copy-model").onclick = () => copy($("copy-model"), file.draft);
    $("clear-model").onclick = () => { editor.replaceAll(""); editor.focus(); };
    $("theme").onclick = () => {
        const theme = document.documentElement.dataset.theme === "dark" ? "light" : "dark";
        document.documentElement.dataset.theme = theme;
        localStorage.setItem("tablemate.theme", theme);
    };
    $("about").innerHTML = INFO;
    $("about").onclick = () => showAbout({
        solver: $("solver").options[[...$("solver").options].findIndex(option => option.value.startsWith($("solver").value))].textContent, /* [...$("solver").options].map((o) => o.textContent).join(", or "), */
        llm: llmLine({ isStatic: !!config.static, models: llmModels, model: assistant ? currentModel() : "" }),
    });
    $("new-file").onclick = newFile;
    $("solve").onclick = () => (solving ? stopSolver() : solve());
    $("output").addEventListener("click", tableButton);
    $("log").checked = localStorage.getItem(LOG_KEY) === "on";
    $("log").onchange = () => localStorage.setItem(LOG_KEY, $("log").checked ? "on" : "off");
    $("several").onclick = askSeveral;
    $("understand").onclick = () => ask(UNDERSTAND.shown, "understand");
    $("write-model").onclick = $("write-rest").onclick = askNext;
    $("composer").onsubmit = (e) => {
        e.preventDefault();
        if (controller) stop();
        else send($("input").value);
    };
    $("input").addEventListener("keydown", (e) => {
        if (e.key === "Enter" && !e.shiftKey && !e.isComposing) {
            e.preventDefault();
            if (!busy()) send($("input").value);
        }
    });
    $("input").addEventListener("input", autosize);
    $("solver").onchange = () => {
        localStorage.setItem(SOLVER_KEY, $("solver").value);
        updateControls();
    };
    $("model").onchange = () => {
        localStorage.setItem(MODEL_KEY, currentModel());
        notice("");
    };
    $("title").addEventListener("input", () => {
        file.title = $("title").value.trim() || "Untitled model";
        scheduleSave();
    });
    document.addEventListener("keydown", (e) => {
        if (e.key === "Enter" && (e.ctrlKey || e.metaKey) && !e.defaultPrevented) {
            e.preventDefault();
            solve();
        }
    });
    $("search").addEventListener("input", () => {
        clearTimeout(searchTimer);
        searchTimer = setTimeout(refreshFiles, 250);
    });
    try {
        config = await loadConfig();
        $("version").textContent = config.version ?? "";
        renderExamples();
        $("log").closest("label").hidden = !!config.static;
        await Promise.all([loadModels(), refreshFiles(), solver.ready()]);
        const version = config.prolog ?? await solver.version();
        if (version) $("solver").options[0].textContent = `CLP(FD) · SWI-Prolog ${version}`;
        if (config.minizinc) $("solver").add(new Option(`HiGHS · MiniZinc ${config.minizinc}`, "minizinc"));
        if (localStorage.getItem(SOLVER_KEY) === "minizinc" && config.minizinc) $("solver").value = "minizinc";
        updateControls();
    } catch (e) {
        notice(`The server is not reachable: ${e.message}`);
        return;
    } finally {
        // the page stays covered, and inert, until the examples, the models and the solver are there
        $("app").inert = false;
        $("app").removeAttribute("aria-busy");
        $("loading").hidden = true;
    }
    if (config.stale?.length)
        notice(`The server's code has changed since it started (${config.stale.join(", ")}): restart it (Ctrl+C, then .venv/bin/python -m web.server).`);
    window.addEventListener("hashchange", openShared);    // a share link pasted into this very page
    const id = location.hash.slice(1);
    if (await openShared()) return;
    if (id && summaries.some((t) => t.id === id)) await openFile(id);
    else newFile();
}

main();
