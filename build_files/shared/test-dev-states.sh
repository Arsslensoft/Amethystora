#!/usr/bin/bash
# Saved database states (ame dev service save|restore|states|drop|branch) against stand-ins for podman (a volume is a folder)
# and systemctl, for 01-tests-dx.sh. The service is stopped around every copy and started again; a copy that fails halfway
# leaves the data as it was and no half state behind; an empty or foreign volume is never restored from nor touched; and the
# data follows the branch on checkout.
#   bash test-dev-states.sh [STATES-HELPER [SERVICES-HELPER [TEMPLATES]]]

set -uo pipefail

HELPER="$(realpath "${1:-/usr/libexec/amethystora-dev-states}")"
export AMETHYSTORA_DEV_SERVICES="$(realpath "${2:-/usr/libexec/amethystora-dev-services}")"
export AMETHYSTORA_DEV_TEMPLATES="$(realpath "${3:-/usr/share/amethystora/dev-services}")"
SERVICES="${AMETHYSTORA_DEV_SERVICES}"
ROOT="$(mktemp -d)"
trap 'rm -rf "${ROOT:?}"' EXIT
export HOME="${ROOT}/home" GIT_CONFIG_NOSYSTEM=1 AMETHYSTORA_DEV_PROC="${ROOT}/proc" AMETHYSTORA_DEV_STATES="${HELPER}"
unset XDG_CONFIG_HOME
export VOLS="${ROOT}/vols" SAYS="${ROOT}/says" CALLS="${ROOT}/calls"
mkdir -p "${HOME}" "${ROOT}/bin" "${VOLS}" "${SAYS}" "${ROOT}/proc"
: >"${CALLS}"
failed=0
fail() {
    echo "test-dev-states: $*" >&2
    failed=1
}

cat >"${ROOT}/bin/podman" <<'STANDIN'
#!/usr/bin/python3
import json, os, shutil, subprocess, sys
args = sys.argv[1:]
vols = os.environ["VOLS"]
says = os.environ["SAYS"]
with open(os.environ["CALLS"], "a") as calls:
    calls.write("podman " + " ".join(args) + "\n")

def labels(name):
    try:
        with open(os.path.join(vols, name, "labels")) as file:
            return json.load(file)
    except OSError:
        return {}

def described(name):
    return {"Name": name, "Mountpoint": os.path.join(vols, name, "_data"), "Labels": labels(name)}

def there(name):
    return os.path.isdir(os.path.join(vols, name, "_data"))

if args[:2] == ["volume", "inspect"]:
    if not there(args[2]):
        sys.exit(1)
    print(json.dumps([described(args[2])]))
elif args[:2] == ["volume", "exists"]:
    sys.exit(0 if there(args[2]) else 1)
elif args[:2] == ["volume", "create"]:
    rest, made = args[2:], {}
    while rest and rest[0] == "--label":
        key, _, value = rest[1].partition("=")
        made[key] = value
        rest = rest[2:]
    if there(rest[0]):
        sys.exit(125)
    os.makedirs(os.path.join(vols, rest[0], "_data"))
    with open(os.path.join(vols, rest[0], "labels"), "w") as file:
        json.dump(made, file)
elif args[:2] == ["volume", "rm"]:
    shutil.rmtree(os.path.join(vols, args[-1]))
elif args[:2] == ["volume", "ls"]:
    key, _, value = args[args.index("--filter") + 1][len("label="):].partition("=")
    print(json.dumps([described(n) for n in sorted(os.listdir(vols)) if labels(n).get(key) == value]))
elif args[0] == "ps":
    path = os.path.join(says, "uses-volume")
    print(open(path).read() if os.path.exists(path) else "", end="")
elif args[0] == "unshare":
    command = args[1:]
    # A copy that dies halfway: part of it written, then an error
    if command[0].endswith("/cp") and os.path.exists(os.path.join(says, "cp-fails")):
        with open(os.path.join(command[-1], "half"), "w") as file:
            file.write("half a copy")
        print("cp: No space left on device", file=sys.stderr)
        sys.exit(1)
    sys.exit(subprocess.run(command).returncode)
STANDIN
cat >"${ROOT}/bin/systemctl" <<'STANDIN'
#!/usr/bin/bash
echo "systemctl $*" >>"${CALLS}"
case "$2" in
    is-active) cat "${SAYS}/active" 2>/dev/null || echo inactive ;;
    stop) echo inactive >"${SAYS}/active" ;;
    start) echo active >"${SAYS}/active" ;;
esac
exit 0
STANDIN
chmod +x "${ROOT}/bin/podman" "${ROOT}/bin/systemctl"
printf '#!/bin/sh\nexit 0\n' >"${ROOT}/bin/ss"
chmod +x "${ROOT}/bin/ss"
export PATH="${ROOT}/bin:${PATH}"

"${SERVICES}" add postgres db >/dev/null || fail "add failed"
"${SERVICES}" add postgres a--b 2>/dev/null && fail "a service name that could be taken for a state's volume"
data="${VOLS}/amethystora-dev-db/_data"
held() { cat "${data}/rows" 2>/dev/null; }
is_active() { [[ "$(cat "${SAYS}/active" 2>/dev/null)" == active ]]; }

"${SERVICES}" save db one >"${ROOT}/out" 2>&1 && fail "a service with no data was saved"
mkdir -p "${data}"
echo first >"${data}/rows"
echo active >"${SAYS}/active"

: >"${CALLS}"
"${SERVICES}" save db one >"${ROOT}/out" 2>&1 || fail "save failed: $(cat "${ROOT}/out")"
[[ "$(cat "${VOLS}/amethystora-dev-db--one/_data/rows")" == first ]] || fail "the state does not hold the data"
is_active || fail "the service was not started again"
stop="$(grep -n 'systemctl --user stop' "${CALLS}" | head -1 | cut -d: -f1)"
copy="$(grep -n 'unshare /usr/bin/cp' "${CALLS}" | head -1 | cut -d: -f1)"
start="$(grep -n 'systemctl --user start' "${CALLS}" | head -1 | cut -d: -f1)"
[[ -n "${stop}" && -n "${copy}" && -n "${start}" ]] && ((stop < copy && copy < start)) || fail "not stopped around the copy: $(cat "${CALLS}")"
grep -q -- '--reflink=auto' "${CALLS}" || fail "no reflink copy"
"${HELPER}" states db | grep '^one ' >/dev/null || fail "the state is not listed"

# A copy that fails halfway: nothing changes, no half state left, the service runs again
echo second >"${data}/rows"
: >"${SAYS}/cp-fails"
"${SERVICES}" save db two >/dev/null 2>&1 && fail "a failed copy was called a success"
[[ ! -e "${VOLS}/amethystora-dev-db--two" ]] || fail "a half state was left"
[[ "$(held)" == second && ! -e "${data}/half" ]] || fail "a failed save changed the data"
"${SERVICES}" restore db one --yes >/dev/null 2>&1 && fail "a failed restore was called a success"
[[ "$(held)" == second && ! -e "${data}/half" ]] || fail "a failed restore changed the data: $(ls "${data}") $(held)"
is_active || fail "the service was left stopped after a failure"
[[ -z "$(find "${VOLS}" -name _amethystora-new)" ]] || fail "an unfinished copy was left behind"
rm "${SAYS}/cp-fails"

"${SERVICES}" restore db one </dev/null >/dev/null 2>&1 && fail "restore without a terminal or --yes"
"${SERVICES}" restore db one --yes >/dev/null || fail "restore failed"
[[ "$(held)" == first ]] || fail "restore did not bring the data back: $(held)"

# A state that was never filled, one of another kind of service, and a volume that is no state at all
podman volume create --label amethystora.dev.state.of=db --label amethystora.dev.state=empty --label amethystora.dev.state.template=postgres amethystora-dev-db--empty
"${SERVICES}" restore db empty --yes >/dev/null 2>&1 && fail "an empty state was restored"
podman volume create --label amethystora.dev.state.of=db --label amethystora.dev.state=other --label amethystora.dev.state.template=mariadb amethystora-dev-db--other
echo x >"${VOLS}/amethystora-dev-db--other/_data/rows"
"${SERVICES}" restore db other --yes >/dev/null 2>&1 && fail "a mariadb state was restored into postgres"
podman volume create amethystora-dev-db--mine
echo keep >"${VOLS}/amethystora-dev-db--mine/_data/rows"
"${SERVICES}" save db mine --yes >/dev/null 2>&1 && fail "a volume that is no state was written over"
"${SERVICES}" drop db mine --yes >/dev/null 2>&1 && fail "a volume that is no state was deleted"
[[ "$(cat "${VOLS}/amethystora-dev-db--mine/_data/rows")" == keep ]] || fail "a foreign volume was touched"
[[ "$(held)" == first ]] || fail "the data changed on a refusal"

# Another container using the volume: not touched
echo other-container >"${SAYS}/uses-volume"
"${SERVICES}" restore db one --yes >/dev/null 2>&1 && fail "restored under a running container"
rm "${SAYS}/uses-volume"

for bad in '../x' 'A' 'x--y' '-x' ''; do
    "${SERVICES}" save db "${bad}" >/dev/null 2>&1 && fail "the state name ${bad} was taken"
done
"${SERVICES}" drop db one </dev/null >/dev/null 2>&1 && fail "drop without a yes"
"${SERVICES}" drop db one --yes >/dev/null || fail "drop failed"
[[ ! -e "${VOLS}/amethystora-dev-db--one" ]] || fail "drop left the state"

# One state for each branch: the data follows the checkout
git config --global user.email test@example.org
git config --global user.name test
git config --global init.defaultBranch main
git init -q "${ROOT}/project"
cd "${ROOT}/project" || exit 1
git commit -q --allow-empty -m start
"${SERVICES}" branch db on >"${ROOT}/out" || fail "branch on failed: $(cat "${ROOT}/out")"
git config --global --get hook.amethystora-states.command | grep ' hook$' >/dev/null || fail "no checkout hook"
git checkout -q -b feature >"${ROOT}/out" 2>&1 || fail "the checkout failed: $(cat "${ROOT}/out")"
[[ "$(held)" == first ]] || fail "a new branch did not keep the data: $(held) $(cat "${ROOT}/out")"
echo on-feature >"${data}/rows"
git checkout -q main >"${ROOT}/out" 2>&1 || fail "back to main failed: $(cat "${ROOT}/out")"
[[ "$(held)" == first ]] || fail "main's data did not come back: $(held) $(cat "${ROOT}/out")"
git checkout -q feature >/dev/null 2>&1
[[ "$(held)" == on-feature ]] || fail "feature's data did not come back: $(held)"
# A copy that fails at a checkout: the checkout goes through, the data stays
: >"${SAYS}/cp-fails"
git checkout -q main >"${ROOT}/out" 2>&1 || fail "a failed copy failed the checkout"
[[ "$(held)" == on-feature ]] || fail "a failed swap changed the data: $(held)"
rm "${SAYS}/cp-fails"
git checkout -q feature >/dev/null 2>&1
git checkout -q main >/dev/null 2>&1
[[ "$(held)" == first ]] || fail "after a failed swap, main's data is lost: $(held)"
"${SERVICES}" branch db off >/dev/null || fail "branch off failed"
git config --global --get-regexp '^hook\.' >/dev/null && fail "the hook is still there after off"

exit "${failed}"
