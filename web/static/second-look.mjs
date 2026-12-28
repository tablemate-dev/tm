// The second look: a whole model that the assistant proposes, and that runs, goes back to it once,
// to be checked against the request before the user reviews it. In a trial on saved models
// (gemma4:12b) this corrected about half of the wrong ones and very few right ones were spoilt;
// showing the plan with the question made no clear difference, so it isn't shown. Pure: no DOM.
import { applied, blockAt, compare, isModel, proposalOf } from "./draft.mjs";
import { correctedText } from "./prompts.mjs";
import { render } from "./markdown.mjs";

export const LOOK = "Your model runs. Does this do what the request asks? Go through the request sentence by sentence, and check that nothing is missing, or stated wrongly. If the model is right, reply with only the word RIGHT. If not, say in a sentence what is wrong, and send the whole corrected model in one ``` code block.";

const REPLIES = 3;          // the look, and two more for a correction that does not read

// The errors of a model's text, by block: the assistant didn't number the lines.
export function placed(error, text) {
    return String(error).replace(/^line (\d+): /gm, (_, n) => {
        const block = blockAt(text, Number(n));
        return block ? `in ${block}: ` : "";
    });
}

export const unread = (error, text) => `Reading your model failed:\n\n${placed(error, text)}\n\nFix it and send the whole model again.`;

// Whether a reply is only the word asked for when there is nothing to correct.
export const saysRight = (content) => /^\W*right\W*$/i.test(content);

// model: the proposed model's text. say(content, kind) sends a message (kind "look" or "fix") and
// gives the assistant's reply, {content, stopped, error}; test(text) gives a model's test, whose
// status is "ok" if it reads, with the text it is of, if that had to be corrected first, and corrections,
// the lines (draft.mjs). corrections: those of model; note: what its test says of its tables (copiesText). Gives {outcome}:
//   "kept"       nothing to correct
//   "corrected"  another model, which reads: with its text, its test, its corrections and the reply it is in
//   "unread"     its corrections don't read: the model stays as it was
//   "stopped"    stopped, or the assistant didn't answer: the same
export async function secondLook(model, say, test, corrections = null, note = "") {
    let message = correctedText(corrections) + (note && `${note}\n\n`) + LOOK;
    for (let i = 0; i < REPLIES; i++) {
        const reply = await say(message, i ? "fix" : "look");
        if (reply.stopped || reply.error) return { outcome: "stopped" };
        const codes = render(reply.content).codes.filter(isModel);
        const change = codes.length ? compare(model, proposalOf(codes)) : null;
        if (!change?.blocks.length) return { outcome: i && !change ? "unread" : "kept" };
        const text = applied(model, change);
        const t = await test(text);
        if (!t) return { outcome: "stopped" };
        const now = t.text ?? text;
        if (t.status === "ok") return { outcome: "corrected", text: now, test: t, reply, corrections: t.corrections };
        message = correctedText(t.corrections) + unread(t.error, now);
    }
    return { outcome: "unread" };
}
