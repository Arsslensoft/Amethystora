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

// The questions after a parsed line: an id asked again replaces itself in place, a gone one leaves, and past MOST the
// new one is left out (the service then lets its connections pass)
export function reduce(questions, message, now) {
    if (message.kind === 'gone')
        return questions.filter(q => q.id !== message.id);
    const card = {...message.card, since: now};
    const at = questions.findIndex(q => q.id === card.id);
    if (at >= 0)
        return questions.map((q, i) => i === at ? {...card, since: q.since} : q);
    return questions.length >= MOST ? questions : [...questions, card];
}

// The line that answers
export function answerLine(id, verdict) {
    return `${JSON.stringify({op: 'answer', id, verdict})}\n`;
}
