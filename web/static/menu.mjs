// A popup menu under a button, as ../../bo-lang/bo/playground/menu.mjs: items of role menuitem,
// closed by a choice, a click outside, Escape or Tab; Up, Down, Home and End move between items.
// One menu is open at a time.

let current = null;          // {menu, button, close}

/**
 * @param {HTMLElement} button the button it opens under (it gets aria-expanded)
 * @param {{label: string, icon?: string, action: () => void, disabled?: boolean, title?: string, danger?: boolean}[]} items
 *   icon: SVG markup
 */
export function openMenu(button, items) {
    const again = current?.button === button;
    current?.close();
    if (again) return;                  // a second click on its button closes it
    const menu = document.createElement("div");
    menu.className = "menu";
    menu.setAttribute("role", "menu");
    for (const item of items) {
        const b = document.createElement("button");
        b.type = "button";
        b.setAttribute("role", "menuitem");
        b.innerHTML = item.icon || "";
        b.append(item.label);
        b.disabled = !!item.disabled;
        if (item.title) b.title = item.title;
        if (item.danger) b.classList.add("danger");
        b.onclick = () => {
            close();
            item.action();
        };
        menu.append(b);
    }
    const enabled = () => [...menu.querySelectorAll("button:not(:disabled)")];
    menu.addEventListener("keydown", (event) => {
        const list = enabled(), at = list.indexOf(document.activeElement);
        if (event.key === "ArrowDown") list[(at + 1) % list.length]?.focus();
        else if (event.key === "ArrowUp") list[(at - 1 + list.length) % list.length]?.focus();
        else if (event.key === "Home") list[0]?.focus();
        else if (event.key === "End") list.at(-1)?.focus();
        else if (event.key === "Escape") { close(); button.focus(); }
        else if (event.key === "Tab") close();
        else return;
        if (event.key !== "Tab") event.preventDefault();
    });
    const outside = (event) => {
        if (!menu.contains(event.target) && !button.contains(event.target)) close();
    };
    function close() {
        menu.remove();
        button.setAttribute("aria-expanded", "false");
        document.removeEventListener("pointerdown", outside, true);
        window.removeEventListener("resize", close);
        if (current?.menu === menu) current = null;
    }
    document.body.append(menu);
    const box = button.getBoundingClientRect();
    const left = Math.min(box.left, window.innerWidth - menu.offsetWidth - 8);
    const below = box.bottom + 4 + menu.offsetHeight <= window.innerHeight;
    menu.style.left = `${Math.max(8, left)}px`;
    menu.style.top = `${below ? box.bottom + 4 : box.top - 4 - menu.offsetHeight}px`;
    button.setAttribute("aria-haspopup", "menu");
    button.setAttribute("aria-expanded", "true");
    document.addEventListener("pointerdown", outside, true);
    window.addEventListener("resize", close);
    current = { menu, button, close };
    enabled()[0]?.focus();
}
