// The record amethystora-adapter-hold writes of a held network adapter, one line "KNOWN ID LABEL": whether this
// machine has used it before, what it is kept as, and what to call it. Anything else is no record.
export function parseRecord(text) {
    const found = /^([01]) [0-9a-z:-]{1,80} ?([A-Za-z0-9 ./()+-]{0,60})\n?$/.exec(text);
    return found ? {known: found[1] === '1', label: found[2].trim()} : null;
}
