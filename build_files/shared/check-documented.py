#!/usr/bin/python3 -I
"""Every command, switch and state topic is one a person can read about and the agent can find.

    check-documented.py CHECKOUT      (the build context, where the image is built)

It fails when:
- a recipe of the just files is named in no page of the manual (as `ame GROUP RECIPE`, English pages);
- a recipe is named in neither a skill nor a knowledge page of the agent's;
- a key of amethystora-security-config is named in no skill or knowledge page (as KEY or key-with-dashes);
- a topic of the `state` tool is named in no skill or knowledge page (as `state TOPIC` or `TOPIC`).

The exceptions below are each with their reason. One that has come to be documented fails the check too, so that the
lists only get shorter."""

import os
import re
import sys

# The justfiles 00-entry.just takes in as modules: their recipes are `ame FILE RECIPE`. The others are `ame RECIPE`
MODULES = ("agent", "apps", "desktop", "dev", "lab", "pill", "plugin", "security", "setup", "system", "vault")

# Recipes not asked of the manual: {command: why}
MANUAL_EXCEPTIONS = {}
# Recipes not asked of the agent's skills and knowledge: {command: why}
AGENT_EXCEPTIONS = {}


def read(path):
    with open(path, encoding="utf-8") as handle:
        return handle.read()


def pages(folder, recurse):
    found = []
    for top, folders, files in os.walk(folder):
        folders.sort()
        found += [read(os.path.join(top, name)) for name in sorted(files) if name.endswith(".md")]
        if not recurse:
            break
    return "\n".join(found)


def recipes(folder):
    """Every command `ame` offers, as it is typed. Private recipes are not offered"""
    for name in sorted(os.listdir(folder)):
        if not name.endswith(".just"):
            continue
        group = name[: -len(".just")]
        private = False
        for line in read(os.path.join(folder, name)).splitlines():
            if line.startswith("["):
                private = private or "private" in line
                continue
            # Quoted defaults hold the = and : that would make a recipe look like an assignment
            header = re.match(r"([a-z][a-z0-9_-]*)(?:\s[^:]*)?:(?!=)", re.sub("\"[^\"]*\"|'[^']*'", "\"\"", line))
            if header and header.group(1) not in ("set", "mod", "import", "alias", "export") and not private:
                yield " ".join(["ame", *([group] if group in MODULES else []), header.group(1)])
            if line and not line.startswith(("#", " ", "\t")):
                private = False


def named(command, text):
    """The command as a whole, also written `ujust ...`, `group::recipe`, or in a line that lists several of one group:
    `ame vault setup`, `open`, `lock`"""
    words = command.split()[1:]
    forms = [r"\s+".join(["ame", *words]), r"\s+".join(["ujust", *words])]
    if len(words) > 1:
        group, recipe = words
        forms += [f"{group}::{recipe}", rf"`ame {group} [^\n]*`{recipe}(?=[` ])"]
    return any(re.search(rf"(?<![\w-]){form}(?![\w-])", text) for form in forms if form)


def main(argv):
    if len(argv) != 1:
        print("usage: check-documented.py CHECKOUT", file=sys.stderr)
        return 64
    share = os.path.join(argv[0], "system_files/shared/usr/share/amethystora")
    manual = pages(os.path.join(share, "manual"), recurse=False)
    agent = pages(os.path.join(share, "agents/skills"), recurse=True) + "\n" + pages(os.path.join(share, "agents/knowledge"), recurse=True)
    wrong = []

    commands = list(recipes(os.path.join(share, "just")))
    # The reading of the just files is what the rest stands on
    for known in ("ame security status", "ame dev vm", "ame lab box", "ame update"):
        if known not in commands:
            wrong.append(f"{known} was not read from the just files")
    for text, exceptions, where in ((manual, MANUAL_EXCEPTIONS, "no page of the manual"), (agent, AGENT_EXCEPTIONS, "no skill or knowledge page")):
        for command in commands:
            if named(command, text) == (command in exceptions):
                wrong.append(f"{command}: named in {where}" if command not in exceptions else f"{command}: documented now, take it off the exceptions")
        wrong += [f"{command}: an exception for no such command" for command in exceptions if command not in commands]

    config = read(os.path.join(argv[0], "system_files/shared/usr/libexec/amethystora-security-config"))
    block = re.search(r"^KEYS=\((.*?)\)\n", config, re.S | re.M)
    keys = re.sub(r"#.*", "", block.group(1)).split() if block else []
    if "WATCHER" not in keys:
        wrong.append("the keys of amethystora-security-config were not read")
    for key in keys:
        if not re.search(rf"(?<![\w-])({key}|{key.lower().replace('_', '-')})(?![\w-])", agent):
            wrong.append(f"{key}: a security key no skill or knowledge page names")

    state = read(os.path.join(argv[0], "apps/agent-tools/src/state.rs"))
    block = re.search(r"pub const TOPICS: \[&str; \d+\] = \[(.*?)\];", state, re.S)
    topics = re.findall(r'"([a-z-]+)"', block.group(1)) if block else []
    if "overview" not in topics:
        wrong.append("the topics of the state tool were not read")
    for topic in topics:
        if not re.search(rf"\bstate {topic}(?![\w-])|`{topic}`", agent):
            wrong.append(f"state {topic}: a topic no skill or knowledge page names")

    for line in wrong:
        print(f"check-documented: {line}", file=sys.stderr)
    if wrong:
        return 1
    print(f"check-documented: {len(commands)} commands, {len(keys)} security keys and {len(topics)} topics are all documented")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
