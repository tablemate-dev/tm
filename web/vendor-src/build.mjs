// Bundles CodeMirror 6 into ../static/vendor/codemirror.js (run `npm install` first).
import { build } from "esbuild";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));

await build({
    entryPoints: [join(here, "entry.js")],
    outfile: join(here, "..", "static", "vendor", "codemirror.js"),
    bundle: true,
    format: "esm",
    minify: true,
    legalComments: "none",
});
