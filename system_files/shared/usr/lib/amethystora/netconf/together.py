# The account-side halves of the network keys in one go (amethystora-security-reader net-proxy,net-trust,net-checks),
# run as the account: each mode's lines carry its name, and a line that it was read to the end. Starting Python once for
# the three costs a third of starting it for each. Each is what its own file in amethystora-security-reader.d does.
import importlib
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from common import Tree, harden

MODES = ("net-proxy", "net-trust", "net-checks")
asked = sys.argv[1].split(",") if len(sys.argv) == 2 else []
if not asked or any(mode not in MODES for mode in asked):
    sys.exit(64)
harden(10 * len(asked))
home = os.path.realpath(os.environ["HOME"])
failed = False
for mode in asked:
    try:
        importlib.import_module(mode[len("net-"):]).scan(Tree(home), False, home).emit({"mode": mode})
        print(f'{{"mode":"{mode}","done":"yes"}}')
    except Exception as error:      # this one is read again by itself, and the others still count
        print(f"amethystora-security-reader: {mode} failed: {type(error).__name__}", file=sys.stderr)
        failed = True
sys.exit(1 if failed else 0)
