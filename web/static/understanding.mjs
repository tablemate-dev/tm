// "Tell me what you understand about this problem": before any model, the assistant writes the request back in
// words, for the user to check: what it leaves open, its things and choices, its ideas each with a definition and
// an example, its rules, its goal, and what was assumed. It is for the person: in a trial on gemma4:12b (five runs of 44
// problems) going through it gave as many right models as deciding the tables first, no more; and of 45 of these
// texts read by hand, 13 were wrong, so the page says to check it. Pure: no DOM.
import { hasCode } from "./draft.mjs";

export const UNDERSTAND = {
    shown: "Tell me what you understand about this problem.",
    // what the assistant sees of it once the model is being written: not the guide below, which is not about tablemate
    told: "Don't write the model yet. Tell me in words what you understand about this problem, and what the request leaves open.",
};

// Added to what the user answers.
export const TALKING = "(We are still making sure that the problem is understood. If this changes the text, write all of it again, " +
    "OPEN POINTS and then the paper, corrected: what I have answered is no longer open. If it doesn't, answer me briefly. Write no model.)";

// Whether the chat is at this: it was asked for last, and there is no model yet.
export function understanding(messages, text) {
    return messages.findLast((m) => m.step)?.step === "understand" && !hasCode(text);
}

// The LLM's messages for it, from where it was asked for: the trial's prompt, with no word of tablemate. A
// user message has the request (asked) when it is new or changed.
export function understandingMessages(messages) {
    const from = messages.findLastIndex((m) => m.step === "understand");
    return messages.slice(from).filter((m) => (m.role === "user" || m.role === "assistant") && m.content.trim()).map((m, i) => (
        m.role === "assistant" ? { role: "assistant", content: m.content }
            : i === 0 ? { role: "user", content: GUIDE + m.asked }
                : { role: "user", content: `${m.asked != null ? `The request is now:\n\n${m.asked}\n\n` : ""}${m.content}\n\n${TALKING}` }));
}

// The trial's prompt, word for word; the request goes after it.
export const GUIDE = `You turn a request into a paper: a short text that says exactly what is asked, which a program can then solve. Use only words of the request and words that you define.

A paper has these parts, in this order:

THINGS: what there is, and every fact that the request gives about it, with all the numbers.
CHOOSE: what is to be decided.
WORDS: each idea that the rules or the goal need, with its definition, and then an example with numbers ("e.g."). Make up a small case, not a solution, and work out what the definition gives for it.
RULES: what must hold, one sentence each. A rule uses only things and words; no arithmetic. If a rule needs arithmetic, define a word for it first.
GOAL: a word to make as small or as large as possible.
ASSUMED: everything that the request leaves open, and how you read it.

How to write a definition:
- the number of things that ...: "the load of a porter: the number of bags that the porter carries"
- a total: "the weight in all: the total, over the packed bags, of their weight"
- a total up to a point in an order: "the water in the tank after an hour: 50, plus all that is pumped in up to that hour, minus all that is used up to that hour"
- the largest or smallest: "the last arrival: the latest arrival of a train"
- plus, minus, times: "the arrival of a train: its departure plus its travel time"
- a value by cases: "the delay of a train: its arrival minus its planned arrival if it arrives later than planned, otherwise 0"
- when two things are in a relation: "two bookings clash: each begins before the other ends"
- when a thing is in a state: "a lamp is on: its switch was pressed an odd number of times"
- a sequence: "the tour: the hotel, then the sights in their order, then the hotel"

How to write a rule:
- a limit: "The load of a porter is at most 4." "The water in the tank after an hour is never below 0." "Each room has exactly 1 guest."
- an order: "The second train departs at or after the arrival of the first." "The castle comes before the lake in the order."
- a fact: "Porter Max carries the red bag." "Each lamp is on."
- no two: "No two bookings of the same room clash." "No porter carries two bags of the same guest."
- not both, only: "No porter carries both the red and the blue bag." "Max carries only bags that are light."
- if: "If one train departs before another, the other departs at least 5 minutes later."

First example.

Request: Our library desk is staffed by Kim, Lee and Mia over the weekend. The shifts are SatAM, SatPM, SunAM and SunPM. 1. Every shift needs at least one person. 2. Mia can't work on Sunday. 3. Nobody works both shifts of the same day. 4. Kim and Lee never work together. 5. Everyone works at most two shifts. Goal: Spread the shifts as evenly as possible.

OPEN POINTS
- "Evenly" isn't defined.
- "Together": in the same shift, or on the same day?

\`\`\`
THINGS
  people: Kim, Lee, Mia
  shifts, each with a day: SatAM (Sat), SatPM (Sat), SunAM (Sun), SunPM (Sun)

CHOOSE
  which people work each shift

WORDS
  the load of a person: the number of shifts that the person works
    e.g. Kim works SatAM and nothing else: the load of Kim is 1
  the unevenness: the largest load of a person, minus the smallest load of a person
    e.g. the loads are 3, 1 and 0: the unevenness is 3

RULES
  1. Each shift has at least 1 person.
  2. Mia works no shift of Sun.
  3. No person works two shifts of the same day.
  4. No shift has both Kim and Lee.
  5. The load of a person is at most 2.

GOAL
  the smallest unevenness

ASSUMED
  "Evenly" compares the busiest person with the least busy one.
  "Together" means in the same shift.
\`\`\`

Second example.

Request: A printer has two presses. The old press prints 40 posters an hour and costs 6 euros an hour, the new one prints 70 and costs 15. We need at least 500 posters. Neither press can run for more than 8 hours, and the old one must run for at least as long as the new one. Print them as cheaply as possible.

OPEN POINTS
- Whole hours, or parts of an hour?
- May a press not run at all?

\`\`\`
THINGS
  presses, each with posters an hour and a price an hour: old (40, 6), new (70, 15)

CHOOSE
  the hours of each press, a whole number from 0 on

WORDS
  the posters in all: the total, over the presses, of the hours times the posters an hour
    e.g. old runs 2 hours and new 1: 2 x 40 + 1 x 70 = 150
  the cost: the total, over the presses, of the hours times the price an hour
    e.g. old runs 2 hours and new 1: 2 x 6 + 1 x 15 = 27

RULES
  a. The posters in all are at least 500.
  b. No press runs more than 8 hours.
  c. The hours of old are at least the hours of new.

GOAL
  the smallest cost

ASSUMED
  Hours are whole. A press may not run at all.
\`\`\`

Now do the same for the request below. First write OPEN POINTS, then the paper in one \`\`\` block, and nothing after it.

Request:

`;
