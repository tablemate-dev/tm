// Share links, as ../../bo-lang/bo/playground/share.mjs: a model (its text, its name, and the
// example it started from, if any) in the link's fragment, compressed where the browser can, so
// that no server is involved. Opening such a link makes a new model of it (app.mjs).

const PARAMETER = "share";

const toBase64Url = (bytes) => {
    let binary = "";
    for (let i = 0; i < bytes.length; i += 0x8000) binary += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
    return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
};

const fromBase64Url = (text) => Uint8Array.from(atob(text.replace(/-/g, "+").replace(/_/g, "/")), (c) => c.charCodeAt(0));

async function pipe(bytes, stream) {
    const writer = stream.writable.getWriter();
    // a corrupt payload fails these too: the error is the reader's, below
    writer.write(bytes).catch(() => {});
    writer.close().catch(() => {});
    return new Uint8Array(await new Response(stream.readable).arrayBuffer());
}

/** The fragment's payload for {title, model, source}: "z" + deflate, or "r" + the raw JSON. */
export async function encodeShare({ title, model, source = null }) {
    const bytes = new TextEncoder().encode(JSON.stringify({ t: title, m: model, ...(source ? { s: [source.domain, source.id] } : {}) }));
    if (typeof CompressionStream === "function") return "z" + toBase64Url(await pipe(bytes, new CompressionStream("deflate-raw")));
    return "r" + toBase64Url(bytes);
}

/** {title, model, source} from a payload, or null if it is not one. */
export async function decodeShare(payload) {
    try {
        let bytes = fromBase64Url(payload.slice(1));
        if (payload[0] === "z") bytes = await pipe(bytes, new DecompressionStream("deflate-raw"));
        else if (payload[0] !== "r") return null;
        const data = JSON.parse(new TextDecoder().decode(bytes));
        if (typeof data.m !== "string" || typeof (data.t ?? "") !== "string") return null;
        const source = Array.isArray(data.s) && data.s.length === 2 && data.s.every((x) => typeof x === "string")
            ? { domain: data.s[0], id: data.s[1] } : null;
        return { title: data.t || "Shared model", model: data.m, source };
    } catch (error) {
        return null;
    }
}

/** A link to `base` (the page's address) that opens the model. */
export async function shareLink(base, content) {
    const url = new URL(base);
    url.hash = `${PARAMETER}=${await encodeShare(content)}`;
    return url.toString();
}

/** The model in a page's fragment (location.hash), or null when there is none, or it is not valid. */
export async function readShare(hash) {
    const match = new RegExp(`^#?${PARAMETER}=([A-Za-z0-9_-]+)$`).exec(hash);
    return match ? decodeShare(match[1]) : null;
}
