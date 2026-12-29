// The About window: the logo, what tablemate is, the solver and the LLM in use, the website, the repository, the license.

import { showDialog } from "./dialog.mjs";

export const REPOSITORY = "https://github.com/tablemate-dev/tm";
export const WEBSITE = "https://tablemate.dev/";
const COPYRIGHT = "© 2026 Mauro DiNuzzo";

/** The LLM line: the assistant's model, or why there is none ({isStatic, models, model}). */
export function llmLine({ isStatic, models, model }) {
    if (isStatic) return "N/A (the assistant needs a local install, with Ollama)";
    if (!models.length) return "N/A (no local LLM found: the assistant needs Ollama running)";
    return model ? `${model} (local, through Ollama)` : "none chosen yet (local, through Ollama)";
}

function link(href, text) {
    const a = document.createElement("a");
    a.href = href;
    a.textContent = text;
    a.target = "_blank";
    a.rel = "noopener";
    return a;
}

function paragraph(...parts) {
    const p = document.createElement("p");
    p.append(...parts);
    return p;
}

function title(...parts) {
    const p = document.createElement("h2");
    p.append(...parts);
    return p;
}

function spacer() {
    const p = document.createElement("p") ;
    p.style.height = "1em";
    return p;
}

/** Opens the About window; solver and llm are the text of their lines. */
export function showAbout({ solver, llm }) {
    const body = document.createElement("div");
    body.className = "about";
    const lines = document.createElement("dl");
    for (const [term, value] of [["Current solver", solver], ["Current LLM", llm]]) {
        const dt = document.createElement("dt"), dd = document.createElement("dd");
        dt.textContent = term;
        dd.textContent = value;
        lines.append(dt, dd);
    }
    const logo = document.createElement("span");
    logo.className = "logo";
    logo.setAttribute("role", "img");
    logo.setAttribute("aria-label", "The tablemate armadillo");
    body.append(
        /* logo, */
        title("About tablemate"),
        paragraph(link(WEBSITE, "tablemate"), " is a table-based modelling language, a bridge between a problem stated in words and a constraint solver. "),
        paragraph("You state the problem as tables with blanks, and each requirement as a constraint; the solver fills in the blanks, ",
                  "and every plan or conflict is reported against your own requirements."),
        lines,
        spacer(),
        paragraph(`${COPYRIGHT} · `, link(`${REPOSITORY}/blob/main/LICENSE`, "MIT License"), " · ",
                  link(`${REPOSITORY}/blob/main/THIRD_PARTY.md`, "third-party credits")),
    );
    return showDialog({ title: "", body, buttons: [{ label: "Close", value: true, kind: "primary" }] });
}
