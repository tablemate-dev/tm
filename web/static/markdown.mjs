// A small Markdown renderer for chat replies: fenced code (also unclosed, while streaming),
// headings, lists, paragraphs, **bold**, *italic* and `code`. Returns {html, codes}: each fenced
// block is <pre data-code="i"> and codes[i] is its text.

const escape = (s) => s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");

function inline(text) {
    return escape(text)
        .replace(/`([^`]+)`/g, "<code>$1</code>")
        .replace(/\*\*([^*]+)\*\*/g, "<strong>$1</strong>")
        .replace(/(^|[^*\w])\*([^*\s][^*]*)\*(?!\w)/g, "$1<em>$2</em>");
}

export function render(text) {
    const lines = text.replace(/\r\n/g, "\n").split("\n");
    const out = [], codes = [];
    let i = 0;
    while (i < lines.length) {
        const line = lines[i];
        const fence = line.match(/^\s*```\s*([\w-]*)\s*$/);
        if (fence) {
            const body = [];
            i++;
            while (i < lines.length && !/^\s*```\s*$/.test(lines[i])) body.push(lines[i++]);
            i++;
            codes.push(body.join("\n"));
            out.push(`<pre data-code="${codes.length - 1}"><code>${escape(body.join("\n"))}</code></pre>`);
            continue;
        }
        const heading = line.match(/^(#{1,6})\s+(.*)$/);
        if (heading) {
            const level = Math.min(heading[1].length + 2, 6);
            out.push(`<h${level}>${inline(heading[2])}</h${level}>`);
            i++;
            continue;
        }
        const item = /^\s*([-*]|\d+[.)])\s+/;
        if (item.test(line)) {
            const ordered = /^\s*\d/.test(line);
            const items = [];
            while (i < lines.length && item.test(lines[i])) {
                let body = lines[i++].replace(item, "");
                while (i < lines.length && /^\s{2,}\S/.test(lines[i]) && !item.test(lines[i])) body += " " + lines[i++].trim();
                items.push(`<li>${inline(body)}</li>`);
            }
            out.push(ordered ? `<ol>${items.join("")}</ol>` : `<ul>${items.join("")}</ul>`);
            continue;
        }
        if (!line.trim()) {
            i++;
            continue;
        }
        const para = [];
        while (i < lines.length && lines[i].trim() && !/^\s*```/.test(lines[i]) && !/^#{1,6}\s/.test(lines[i]) && !item.test(lines[i]))
            para.push(lines[i++]);
        out.push(`<p>${inline(para.join("\n")).replace(/\n/g, "<br>")}</p>`);
    }
    return { html: out.join("\n"), codes };
}

export { escape };
