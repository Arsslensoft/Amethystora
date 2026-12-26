// The logic of ask before connect that needs no screen (build_files/shared/test-outbound-model.mjs runs it): what the
// service's lines say, and which question the card shows.

// The longest line taken from the service, in characters
export const LONGEST = 8192;
// Questions kept at most; the service keeps eight an account
export const MOST = 8;
export const NOTES = ['sandbox', 'started', 'mismatch', 'writable'];

// A line of the service's: {kind: 'ask', card} or {kind: 'gone', id}, or null for anything else
export function parseLine(line) {
    if (typeof line !== 'string' || line.length > LONGEST)
        return null;
    let message;
    try {
        message = JSON.parse(line);
    } catch {
        return null;
    }
    if (message?.event === 'gone' && Number.isSafeInteger(message.id))
        return {kind: 'gone', id: message.id};
    const card = message?.event === 'ask' ? message.card : null;
    if (!card || !Number.isSafeInteger(card.id) || card.id <= 0 || !Number.isInteger(card.port) || !NOTES.includes(card.note))
        return null;
    for (const key of ['name', 'program', 'claimed', 'host', 'address']) {
        if (typeof card[key] !== 'string')
            return null;
    }
    return {kind: 'ask', card};
}

// Milliseconds the question on the card ignores Allow once and Always, so that a click meant for what was there is not taken
export const SETTLE = 700;

// What a person reads of a question, to tell one asked again as it was from one that says something else
function words(question) {
    return JSON.stringify(Object.entries(question).filter(([key]) => key !== 'since').sort(([a], [b]) => (a < b ? -1 : 1)));
}

// The questions after a parsed line: an id asked again replaces itself in place, a gone one leaves, and past MOST the
// new one is left out (the service then lets its connections pass). The card shows the first alone: its `since` (NOW, in
// microseconds) is when it became the first, or last said something else, never when it came to wait behind another
export function reduce(questions, message, now) {
    let next;
    if (message.kind === 'gone') {
        next = questions.filter(q => q.id !== message.id);
    } else {
        const card = {...message.card, since: now};
        const at = questions.findIndex(q => q.id === card.id);
        if (at >= 0)
            next = questions.map((q, i) => i === at ? {...card, since: q.since} : q);
        else
            next = questions.length >= MOST ? questions : [...questions, card];
    }
    if (next.length > 0 && (questions.length === 0 || words(next[0]) !== words(questions[0])))
        next = shownAt(next, now);
    return next;
}

// The questions with the first on the card since NOW: the card was made anew, with its buttons where other things were
export function shownAt(questions, now) {
    return questions.map((q, i) => i === 0 ? {...q, since: now} : q);
}

// Whether VERDICT on a question is taken at NOW: Block always, the others once the question has been there a moment
export function taken(question, verdict, now) {
    return verdict === 'block' || (now - question.since) / 1000 >= SETTLE;
}

// The line that answers
export function answerLine(id, verdict) {
    return `${JSON.stringify({op: 'answer', id, verdict})}\n`;
}
