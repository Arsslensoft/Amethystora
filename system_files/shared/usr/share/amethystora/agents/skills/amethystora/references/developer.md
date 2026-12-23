# Developer and lab commands

`state developer` says what is set up: services, machines, fetched programs, names, the secret check, the install
guard, the git identity and the last crash of a project's program. On the base image most of this needs the developer
image (`ame system devmode on`, or `ame system rebase`); `ame dev service`, `ports` and `gpu` work everywhere. Details of
each are in the knowledge page `dev.md` and the manual (`search` them).

## When to reach for which

| The person wants | Command | Yours? |
| --- | --- | --- |
| a database or mail catcher | `ame dev service add postgres db` | hand over with `run`; `list` is yours |
| to know what holds a port | `ame dev ports --json` | yes |
| CUDA or ROCm in a container | `ame dev gpu` (`--pull`, `--deep` download) | without flags |
| why a build will not run here | `ame dev doctor` | yes |
| disk back from old builds | `ame dev clean --json`, then they tick | `--json` only |
| a crash explained | `ame dev crash last`, `trace PID` | yes; `debug` is theirs |
| secrets kept out of commits | `ame dev secrets on` | `on`, `status`; not `off` or `allow` |
| the right name on commits | `ame dev identity`, `identity list` | reading only |
| holes in a project's dependencies | `ame dev audit` | yes, without `--yes` (it asks before downloading lists) |
| npm, pip, cargo kept from their keys | `ame dev install-guard on` | `on`, `status`; not `off` |
| to run untrusted code | `ame dev run-closed -- CMD` | yes with no option: folder writable, keys hidden, no network |
| to try a pull request | `ame dev try URL`, `try run -- CMD`, `try end` | theirs; `list` is yours |
| the requests a program sends | `ame dev https -- CMD` | theirs |
| a slow network | `ame dev slow 3g -- CMD` | theirs |
| to step backwards through a bug | `ame dev record -- CMD`, `replay` | theirs |
| where the time goes | `ame dev profile -- CMD` | theirs |
| to open a project, its container or CI | `ame dev open NAME`, `close`, `container up`, `ci` | `open`, `close` yes; containers and CI theirs |
| a name instead of a port | `ame dev names on`, `name shop 5174`, `ame dev share 5174` | `name` yes; `names on` and `share` theirs |
| another system in a window | `ame dev vm new fedora`, `vm list` | `list`; the rest theirs |
| scanners without installing them | `ame dev tools list` (ShellCheck, YARA, binwalk, ...) | `list` |
| to test an image before rebasing | `ame system try-image IMAGE`, `next` | theirs |
| which projects count | `ame dev projects list`, `add`, `remove` | yes |
| Docker's socket | `ame dev docker` (`on` is root-equivalent) | not `on` |

## The security lab

For testing only what the person has the right to test. All of it is theirs to run; you may list: `ame lab box list`,
`ame lab room list`, `ame lab room status NAME`.

- `ame lab box new NAME`, `enter`, `add NAME PACKAGE`: a Kali Linux container with no network, for challenges and files.
- `ame lab room new NAME --from DATE --until DATE --targets FILE`, `open`, `enter`, `close`: a room that reaches only its
  written scope, between its dates. Never write a scope for them or widen one.
- `ame lab vm DISK|ISO`: a machine with no network card, for a sample. `ame lab network`, `ame lab remove`.

## Security work on a file or a program

`ame security inspect` (read a folder, yours), `inspect-script`, `dissect`, `verify`, `watch-run`, `capture` and
`test-browser` are in `references/security.md`, "Files, downloads and code you did not write".

## What is never yours

Wrappers that run a command the checks do not see (`profile`, `https`, `slow`, `record`), anything that downloads and
runs somebody else's code (`try`, `container`, `ci`, `lab`), shows this computer to others (`share`, `names on`), or
loosens a protection (`install-guard off`, `secrets off`, `docker on`), and what opens a held run or hands it a secret
(`--open-home`, `--with-token`, `run-closed --net` or `--home`). Name the command and say what it does.
