#!/usr/bin/bash
# test-agent-skills.sh [ROOT]: the agent's skills lead to every feature, and to nothing that is not there. ROOT is where the
# image's files are (default /). Run at build time (20-tests.sh) and by CI (tests/ci/tests.txt).
#   - every page of the manual is in the skill's feature map (references/features.md), and every page it names exists
#   - the main skill names the map, and every group of `ame` commands is in it
#   - every `ame` command a skill or the manual names is one `ame` has (the agent reads the manual as its source), with
#     the actions of `ame update` and `ame backup`. A word after a command (`ame agent profile WORD`) is not checked
#   - every program and file of the image a skill or the manual names in code is there
#   - the map gives no command bare that flips its switch when nothing follows it
#   - the map marks as the person's (theirs) every command the agent's tools refuse, asked of the tools themselves
#     (amethystora-agent-tools feature-map)
set -euo pipefail

ROOT="${1:-/}"
export ROOT="${ROOT%/}"
DUMP="$(mktemp)"
trap 'rm -f "${DUMP}"' EXIT
just --justfile "${ROOT}/usr/share/amethystora/just/00-entry.just" --dump --dump-format json >"${DUMP}"

python3 -I - "${DUMP}" <<'PY'
import json, os, pathlib, re, sys

root = pathlib.Path(os.environ["ROOT"] or "/")
share = root / "usr/share/amethystora"
skills, manual = share / "agents/skills", share / "manual"
dump = json.load(open(sys.argv[1]))
wrong = []

pages = {pathlib.PurePath(page).name for section in json.load(open(manual / "pages.json")) for page in section["pages"]}
text = (skills / "amethystora/references/features.md").read_text()
# A page is named in the first column of the map's tables
named = set()
for line in text.splitlines():
    if line.startswith("| `"):
        named |= set(re.findall(r"`([a-z0-9-]+\.md)`", line.split("|")[1]))
assert len(named) > 50, "the map's tables were not read"
wrong += [f"features.md does not name the manual's {page}: add it to the map, with its commands" for page in sorted(pages - named)]
wrong += [f"features.md names {page}, which is no page of the manual" for page in sorted(named - pages)]
wrong += [f"the manual's {page.name} is not in pages.json" for page in sorted(manual.glob("*.md")) if page.name not in pages]
# Marked by hand as the person's, whatever the tools' list says of them
for command in ("ame system powerwash", "ame security fingerprint", "ame backup setup", "ame plugin add"):
    if not re.search(rf"`{command}` \(theirs", text):
        wrong.append(f"features.md does not mark `{command}` (theirs)")
if "references/features.md" not in (skills / "amethystora/SKILL.md").read_text():
    wrong.append("the main skill does not name the map, references/features.md")


def names(module):
    return set(module.get("recipes", {})) | set(module.get("aliases", {}))


groups = {name: names(module) for name, module in dump["modules"].items()}
alone = names(dump)
# The two commands with actions of their own: the words their recipe compares the first argument with
actions = {}
for name in ("update", "backup"):
    body = "\n".join("".join(part if isinstance(part, str) else "{{}}" for part in line) for line in dump["recipes"][name]["body"])
    actions[name] = set(re.findall(r"== \"?([a-z][a-z-]+)", body)) | {
        word for label in re.findall(r"^ {4}(?! )([^()\n]+)\)", body, re.M) for word in re.findall(r"(?:^|\| )([a-z][a-z-]+)", label)}
    assert len(actions[name]) >= 4, f"the actions of ame {name} were not read: {actions[name]}"
for name in sorted(groups):
    if not re.search(rf"\bame {name}\b", text):
        wrong.append(f"features.md names no command of ame {name}")

# `ame GROUP COMMAND`, in code. A word that stands for one (GROUP, <group>) is not a command's name
CODE = re.compile(r"```.*?```|`[^`]+`", re.S)
AME = re.compile(r"(?<![\w./-])ame +([a-z][a-z0-9-]*)(?: +([a-z][a-z0-9-]*))?")
checked = 0
for file in sorted(skills.rglob("*.md")) + sorted(manual.glob("*.md")):
    where = file.relative_to(share)
    for code in CODE.findall(file.read_text()):
        for first, second in AME.findall(code):
            checked += 1
            if first in groups:
                if second and second not in groups[first]:
                    wrong.append(f"{where}: ame {first} {second} is not a command")
            elif first not in alone:
                wrong.append(f"{where}: ame {first} is not a command")
            elif second and first in actions and second not in actions[first]:
                wrong.append(f"{where}: ame {first} {second} is not an action of ame {first}")
assert checked > 300, f"only {checked} commands were read"

# A switch that flips when its command has nothing after it: the map gives the value
flips = set()
for file in (share / "just").glob("*.just"):
    comment = ""
    for line in file.read_text().splitlines():
        if line.startswith("#"):
            comment += line
        elif not line.startswith("["):
            recipe = re.match(r"([a-z][a-z-]*) (?:STATE|VALUE|ACTION)=\"\"", line)
            if recipe and re.search(r"without (?:it|STATE|VALUE|ACTION|on or off),? it flips", comment, re.I):
                flips.add(f"ame {file.stem} {recipe[1]}")
            comment = ""
assert len(flips) > 8, f"only {len(flips)} switches that flip were found"
wrong += [f"features.md gives {command} with no value, which flips it" for command in sorted(flips) if f"`{command}`" in text]

# Programs and files of the image. Not a pattern (amethystora-*, PAGE.md), nor the mark only a sealed image has, which the
# skills say to look for. In the manual, whose examples hold made-up programs, images and themes, only the image's own files,
# and a program's name where it is run: after sudo, or with words after it
FILE = re.compile(r"(?<![\w./~-])(/usr/(?:libexec|bin|share/amethystora)/[A-Za-z0-9_./@-]+)(?![A-Za-z0-9_./*<{$-])")
PROGRAM = re.compile(r"(?:^|\bsudo |[|;&] ?)(amethystora-[a-z0-9-]+)(?![\w.*<{$/@-])", re.M)
programs = {path.name for folder in ("usr/bin", "usr/libexec") for path in (root / folder).glob("amethystora-*")}
programs |= {path.name for path in skills.iterdir()}
programs.add("amethystora-forensic")  # Only in the ISO started to look at a machine (iso/live/forensic)
looked = 0
for file in sorted(skills.rglob("*.md")) + sorted(manual.glob("*.md")):
    where = file.relative_to(share)
    ours = skills in file.parents
    for code in CODE.findall(file.read_text()):
        inner = code.strip("`")
        for path in FILE.findall(inner):
            if re.search(r"/[A-Z]+\b", path) or not (ours or not path.startswith("/usr/bin/") or "amethystora" in path):
                continue
            looked += 1
            if path != "/usr/share/amethystora/sealed" and not (root / path.rstrip("./").lstrip("/")).exists():
                wrong.append(f"{where}: {path} is not in the image")
        for program in PROGRAM.findall(inner):
            if not ours and not re.search(rf"sudo {program}|{program} +[a-z-]", inner):
                continue
            looked += 1
            if program not in programs:
                wrong.append(f"{where}: {program} is no program of the image")
assert looked > 100, f"only {looked} programs and files were read"

for line in dict.fromkeys(wrong):
    print("test-agent-skills:", line, file=sys.stderr)
print(f"test-agent-skills: {len(pages)} pages, {checked} commands" + (f", {len(set(wrong))} wrong" if wrong else ": ok"))
sys.exit(bool(wrong))
PY

# The published image's program may be older than this command; the one an image is built with (AMETHYSTORA_TEST_OWN_TOOLS=1,
# from 20-tests.sh) never is, so there it is always asked. It reads the entry file of the image it runs in
TOOLS=/usr/libexec/amethystora-agent-tools
if [[ ${AMETHYSTORA_TEST_OWN_TOOLS:-} == 1 ]] || grep -qaF 'feature-map: ' "${TOOLS}" 2>/dev/null; then
    "${TOOLS}" feature-map "${ROOT}/usr/share/amethystora/agents/skills/amethystora/references/features.md"
else
    echo "test-agent-skills: this image's tools have no feature-map command yet: what they refuse was not compared"
fi
