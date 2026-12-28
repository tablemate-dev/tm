// Several models of the same request, written independently and solved, and how many give the same answer.
// In a trial on gemma4:12b (five attempts at each of 44 problems) the answer most of them gave was right
// for 35, one attempt's for 28; an answer that four gave was never wrong, one that two gave often was. So
// the page says how many agree, never that they are right, and the user chooses. Pure: no DOM.
import { isModel } from "./draft.mjs";
import { render } from "./markdown.mjs";
import { STEPS } from "./tables-first.mjs";
import { cellText, factsText, objectivesOf } from "./prompts.mjs";
import { shapeTest } from "./testing.mjs";

export const ENOUGH = 3;            // as many alike can't be outvoted by the rest of MOST
export const MOST = 5;
const ROUNDS = 3;                   // a model, and two more if it doesn't run

// An attempt's first message: the trial's, word for word (bench/run.py's prompt, with the tables first).
export const asked = (language, request) =>
    `Write the request as a model in tablemate. This is its language:\n\n${language.trim()}\n\n--- Request ---\n${request.trim()}\n\n${STEPS.tables.told}`;

const NO_CODE = "I found no code block in your reply. Reply with only the model, in one ``` code block.";
const failed = (error) => `Reading your model failed:\n\n${error}\n\nFix it and send the whole model again.`;

// One attempt, a conversation of its own: the tables, then the model, then its errors if it doesn't run.
// say(messages) gives the reply {content, stopped, error}; check(text) and solve(text) a result of
// src/service.pl; on(state) hears "tables", "model", "solving" or "fixing". Gives {model, result}, or
// {failed: why, model}, {stopped: true}, or {error} if the assistant can't be asked.
export async function attempt(language, request, { say, check, solve, on = () => {} }) {
    const messages = [];
    const tell = async (content) => {
        messages.push({ role: "user", content });
        const reply = await say(messages);
        messages.push({ role: "assistant", content: reply.content });
        return reply;
    };
    on("tables");
    let reply = await tell(asked(language, request)), model = null, why = "";
    if (reply.stopped || reply.error) return reply.stopped ? { stopped: true } : { error: reply.error };
    for (let round = 0; round < ROUNDS; round++) {
        on(round ? "fixing" : "model");
        reply = await tell(round ? why : STEPS.model.told);
        if (reply.stopped || reply.error) return reply.stopped ? { stopped: true } : { error: reply.error };
        const code = render(reply.content).codes.filter(isModel).at(-1);
        if (!code) {
            why = NO_CODE;
            continue;
        }
        model = code.trim();
        on("solving");
        let result = await check(model);
        if (result.status !== "ok" && result.corrected) {       // slips with one possible meaning (src/correct.pl)
            const again = await check(result.corrected);
            if (again.status === "ok") [model, result] = [result.corrected.trim(), again];
        }
        if (result.status === "ok") result = await solve(model);
        if (result.status === "ok") {
            const { prolog, minizinc, ...rest } = result;
            return { model, result: rest };
        }
        why = failed(result.error);
    }
    return { failed: why === NO_CODE ? "it wrote no model" : why.split("\n")[2], ...(model && { model }) };
}

// Attempts one after the other, added to attempts, until ENOUGH agree or there are MOST. changed() hears of
// every step; the last of attempts has a state while it runs. Stopped, the attempt under way is dropped.
export async function vote(attempts, language, request, { changed = () => {}, ...calls }) {
    while (attempts.length < MOST && (tally(attempts)[0]?.attempts.length ?? 0) < ENOUGH) {
        const a = { state: "tables" };
        attempts.push(a);
        let out;
        try {
            out = await attempt(language, request, { ...calls, on: (state) => { a.state = state; changed(); } });
        } catch (e) {
            out = e.name === "AbortError" ? { stopped: true } : { failed: e.message };
        }
        delete a.state;
        if (out.stopped || out.error) {
            attempts.pop();
            return out;
        }
        Object.assign(a, out);
        changed();
    }
    return { ended: true };
}

// An attempt's answer, to compare: that there is no plan, or the best value of its goal (of each, if ranked);
// without a goal, only that there is a plan. null if it has none: it didn't run, or the time ran out.
export function answerOf(a) {
    const answer = a.result?.answer;
    if (answer?.status === "unsat") return "no plan";
    return answer?.status === "sat" ? JSON.stringify(objectivesOf(a.result).map((o) => o.value)) : null;
}

const hasGoal = (a) => a.result?.answer?.status === "sat" && objectivesOf(a.result).length > 0;

// The attempts by answer: [{answer, attempts: [place]}], the most common first and, of as many, the one that came first.
export function tally(attempts) {
    const groups = new Map();
    attempts.forEach((a, i) => {
        const answer = answerOf(a);
        if (answer !== null) groups.set(answer, [...(groups.get(answer) ?? []), i]);
    });
    return [...groups].map(([answer, places]) => ({ answer, attempts: places })).sort((x, y) => y.attempts.length - x.attempts.length);
}

// An answer in words: "total_cost 6"; the names are that model's.
export function answerText(a) {
    const status = a.result?.answer?.status;
    if (status === "unsat") return "no plan";
    if (status === "timeout") return "no answer in time";
    if (status !== "sat") return "didn't run";
    return objectivesOf(a.result).map((o) => `${o.name ?? "objective"} ${cellText(o.value)}`).join(", then ") || "a plan (no goal)";
}

// What the attempts say together, once they have ended.
export function verdictOf(attempts) {
    const groups = tally(attempts), n = attempts.length, top = groups[0];
    const of = `of ${n}`;
    if (!n) return "Stopped before the first model.";
    if (!top) return n === 1 ? "The model gave no answer." : `None ${of} models gave an answer.`;
    if (top.attempts.length === 1 && groups.length === 1) return n === 1 ? "Only one model: nothing to compare it with." : `Only one ${of} models gave an answer: nothing to compare it with.`;
    if (groups.length === 1) {
        const first = attempts[top.attempts[0]];
        if (first.result.answer.status === "sat" && !hasGoal(first))
            return `${top.attempts.length} ${of} models have a plan, but no goal: there is no value to compare, so this says little. Look at their plans and constraints.`;
        return `${top.attempts.length} ${of} models agree.`;
    }
    const most = top.attempts.length;
    return (most > n / 2 ? `${most} ${of} models agree, and others don't. ` : "The models disagree. ") +
           "Different answers mean that the models say different things: compare what they require.";
}

// What is certain of an attempt's model (factsText), beside its plan.
export const factsOf = (a) => (a.result ? factsText({ ...shapeTest(a.result, []), tables: a.result.tables }) : "");
