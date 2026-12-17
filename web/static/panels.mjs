// The side panels (the sidebar on the left, the assistant on the right): each folds to a thin rail
// with a button to open it again, and is resized by dragging its inner edge (or with the arrow keys
// on it; a double click goes back to the default width). Whether it is open, and its width, are
// kept between visits. As ../../bo-lang/bo/playground/sidebar.mjs.

const MIN_PAGE = 420;        // what the workspace keeps, at least

/**
 * @param {object} parts
 * @param {HTMLElement} parts.app the grid; it gets the panel's width as the CSS variable `--${name}-w`
 * @param {HTMLElement} parts.panel the panel; it gets the class "folded" when folded
 * @param {HTMLElement} parts.content what is hidden (and inert) when folded
 * @param {HTMLElement} parts.toggle the button that folds and opens it
 * @param {HTMLElement} parts.resizer the draggable edge (role="separator")
 * @param {string} parts.name "sidebar" or "assistant" (the keys in localStorage, the CSS variable)
 * @param {"left" | "right"} parts.side which side of the page it is on
 * @param {number} parts.min @param {number} parts.max widths in pixels
 * @param {boolean} [parts.open] open at first, unless the visitor folded it last time
 * @param {(open: boolean) => void} [parts.onChange]
 */
export function createPanel({ app, panel, content, toggle, resizer, name, side, min, max, open = true, onChange = () => {} }) {
    const KEY = `tablemate.${name}`, WIDTH_KEY = `tablemate.${name}-width`;
    const variable = `--${name}-w`;
    const limit = () => Math.max(min, Math.min(max, window.innerWidth - MIN_PAGE));
    const clamp = (px) => Math.min(limit(), Math.max(min, Math.round(px)));
    const width = () => Math.round(panel.getBoundingClientRect().width);
    const isOpen = () => !panel.classList.contains("folded");
    const label = toggle.dataset.label || name;

    function setWidth(px, save = false) {
        const w = clamp(px);
        app.style.setProperty(variable, `${w}px`);
        resizer.setAttribute("aria-valuenow", String(w));
        if (save) localStorage.setItem(WIDTH_KEY, String(w));
    }

    function setOpen(opening, save = true) {
        panel.classList.toggle("folded", !opening);
        app.classList.toggle(`${name}-folded`, !opening);
        content.inert = !opening;
        resizer.hidden = !opening;
        toggle.setAttribute("aria-expanded", String(opening));
        toggle.title = opening ? `Fold the ${label}` : `Open the ${label}`;
        toggle.setAttribute("aria-label", toggle.title);
        if (save) localStorage.setItem(KEY, opening ? "open" : "folded");
        onChange(opening);
    }

    toggle.addEventListener("click", () => setOpen(!isOpen()));
    resizer.setAttribute("aria-valuemin", String(min));
    resizer.setAttribute("aria-valuemax", String(max));
    resizer.addEventListener("pointerdown", (event) => {
        event.preventDefault();
        resizer.setPointerCapture(event.pointerId);
        app.classList.add("resizing");
        const box = panel.getBoundingClientRect();
        const at = (e) => (side === "left" ? e.clientX - box.left : box.right - e.clientX);
        const move = (e) => setWidth(at(e));
        const stop = (e) => {
            resizer.removeEventListener("pointermove", move);
            resizer.removeEventListener("pointerup", stop);
            resizer.removeEventListener("pointercancel", stop);
            app.classList.remove("resizing");
            setWidth(at(e), true);
        };
        resizer.addEventListener("pointermove", move);
        resizer.addEventListener("pointerup", stop);
        resizer.addEventListener("pointercancel", stop);
    });
    resizer.addEventListener("keydown", (event) => {
        const step = (event.shiftKey ? 80 : 24) * (side === "left" ? 1 : -1);
        if (event.key === "ArrowRight") setWidth(width() + step, true);
        else if (event.key === "ArrowLeft") setWidth(width() - step, true);
        else return;
        event.preventDefault();
    });
    resizer.addEventListener("dblclick", () => {
        app.style.removeProperty(variable);
        localStorage.removeItem(WIDTH_KEY);
    });
    const saved = Number(localStorage.getItem(WIDTH_KEY));
    if (saved) setWidth(saved);
    window.addEventListener("resize", () => {
        if (app.style.getPropertyValue(variable)) setWidth(parseInt(app.style.getPropertyValue(variable), 10));
    });
    const was = localStorage.getItem(KEY);
    setOpen(was ? was === "open" : open, false);
    return { open: () => setOpen(true), fold: () => setOpen(false), isOpen };
}
