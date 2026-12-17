// The About window: what tablemate is, the solver and the LLM in use, the repository, the license.

import { showDialog } from "./dialog.mjs";

export const REPOSITORY = "https://github.com/MauroDiNuzzo/tablemate";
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
    body.append(
        paragraph("tablemate is a table-based modelling language, a bridge between a problem stated in words and a constraint solver. ",
                  "You state the problem as tables with blanks, and each requirement as a constraint; the solver fills in the blanks, ",
                  "and every plan or conflict is reported against your own requirements."),
        lines,
        paragraph(link(REPOSITORY, "github.com/MauroDiNuzzo/tablemate")),
        paragraph(`${COPYRIGHT} · `, link(`${REPOSITORY}/blob/main/LICENSE`, "MIT License"), " · ",
                  link(`${REPOSITORY}/blob/main/THIRD_PARTY.md`, "third-party credits")),
    );
    return showDialog({ title: "About tablemate", body, buttons: [{ label: "Close", value: true, kind: "primary" }] });
}
