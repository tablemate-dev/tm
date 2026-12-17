// A small modal dialog on the native <dialog> element (which gives the backdrop, the focus trap
// and the semantics), from ../../bo-lang/bo/playground-plus/client/dialog.mjs: a title, a body
// (text or a node) and buttons. It resolves to the value of the button chosen, or to cancelValue
// when dismissed (Escape, or a click outside). Its look is in style.css (.dialog).

/**
 * @param {{title: string, body?: string | Node, buttons: {label: string, value: *, kind?: "primary" | "danger" | "plain"}[],
 *          cancelValue?: *, focusValue?: *}} options focusValue: the button focused first (else the first)
 * @returns {Promise<*>}
 */
export function showDialog({ title, body = "", buttons, cancelValue = undefined, focusValue }) {
    return new Promise((resolve) => {
        const dialog = document.createElement("dialog");
        dialog.className = "dialog";
        const titleId = `dialog-${Math.random().toString(36).slice(2)}`;
        dialog.setAttribute("aria-labelledby", titleId);
        const heading = document.createElement("h2");
        heading.id = titleId;
        heading.textContent = title;
        const content = document.createElement("div");
        content.className = "dialog-body";
        content.append(body);               // text goes in as text, never as markup
        const row = document.createElement("div");
        row.className = "dialog-buttons";

        // finished by whoever closes it first (the browser's close event may be late in a background tab)
        let finished = false, focus = null;
        const finish = (value = cancelValue) => {
            if (dialog.open) dialog.close();
            if (finished) return;
            finished = true;
            dialog.remove();
            resolve(value);
        };
        for (const { label, value, kind = "plain" } of buttons) {
            const button = document.createElement("button");
            button.type = "button";
            button.textContent = label;
            if (kind !== "plain") button.classList.add(kind);
            button.addEventListener("click", () => finish(value));
            row.append(button);
            if (focus === null || (focusValue !== undefined && value === focusValue)) focus = button;
        }
        dialog.addEventListener("keydown", (event) => {
            if (event.key !== "Escape") return;
            event.preventDefault();
            finish();
        });
        // a click on the backdrop (the dialog element itself, outside its box) dismisses it
        dialog.addEventListener("click", (event) => {
            if (event.target !== dialog) return;
            const box = dialog.getBoundingClientRect();
            if (event.clientX < box.left || event.clientX > box.right || event.clientY < box.top || event.clientY > box.bottom) finish();
        });
        dialog.addEventListener("close", () => finish());
        dialog.append(heading, content, row);
        document.body.append(dialog);
        dialog.showModal();
        focus?.focus();
    });
}

/** A yes/no question: confirmLabel is the costly choice, cancelLabel (focused) keeps things as they are. */
export function confirmDialog({ title, body, confirmLabel, cancelLabel = "Cancel", danger = true }) {
    return showDialog({
        title, body,
        buttons: [{ label: cancelLabel, value: false, kind: "plain" }, { label: confirmLabel, value: true, kind: danger ? "danger" : "primary" }],
        cancelValue: false,
        focusValue: false,
    });
}
