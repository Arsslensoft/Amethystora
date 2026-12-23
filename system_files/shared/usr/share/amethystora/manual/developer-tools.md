# Tools for developers

*Developer image.* Small tools for the parts of the day that go wrong: a secret in a commit, the wrong name on it, a
build that will not run, a crash, a disk full of old builds. All of them work on this computer, and send nothing without asking.
On the other images the same commands say that they need the [developer image](developer.md).

## Your projects

`ame dev clean`, `ame dev doctor` and the crash card look at your projects: every folder under your home with a
`.git`. To have them look at some only:

```bash
ame dev projects add ~/work           # from now on, only what is added
ame dev projects list
ame dev projects remove ~/work
```

## Stop a secret before it is committed

```bash
ame dev secrets on                    # every repository of this account
ame dev secrets off
```

A commit that adds a private key, or a key or token of a service whose keys can be told apart (AWS, GitHub, GitLab,
Slack, Stripe, Google, OpenAI, Anthropic and others), is stopped. It names the file and the line, never the value.
The repository's own hooks still run. [Control](control.md)'s **System** page has the same switch.

- `ame vault password add NAME` keeps the value in the Vault, and `ame vault run NAME -- COMMAND` hands it to a program.
- A test value: put `amethystora-allow-secret` in a comment on its line, or run the `ame dev secrets allow ...` line
  the refusal prints.
- `git commit --no-verify` skips the check once.

It looks at what the commit adds, not at what is in the repository already, and reads it as text whatever the
repository's `.gitattributes` or diff settings say. What it cannot read it names: a file over 100 MiB, an archive, a
file kept by Git LFS. `ame dev secrets`, run in a repository, says if that repository's own settings switch the check
off. With `gitleaks` installed, that looks too.

## The right name on every commit

```bash
ame dev identity add work --email you@company.example --key work-key --path ~/work
ame dev identity                      # which name and address git takes in this folder
ame dev identity list
ame dev identity remove work
```

Repositories under `~/work` then commit and sign with the work address and the key `work-key` of the
[Vault](vault.md) (`ame vault key new work-key --kind=ssh`; the Vault has to be open). `--remote
'git@example.org:company/**'` chooses by the remote's address instead of the folder. The terminal's prompt names the
identity. Nothing is written into any repository.

## Why won't it work here

```bash
cd ~/work/shop && ame dev doctor
```

It reads the project and the machine, and says what stands in the way: file watchers used up, a port taken or below
1024, a mounted folder SELinux will refuse, Docker's socket off, missing headers, a full `/tmp`, and the limits a
debugger, a profiler or a large build meets. Each finding says what to do. It changes nothing.

## Room back from old builds

```bash
ame dev clean                         # or: ame dev clean ~/work/old-shop
```

It lists what a build makes again (`node_modules`, `target`, `.venv`, `build` and the like) with its size and how long
the project has been untouched. Only the ones you tick are deleted. A folder holding files git tracks, or a repository
of its own, is never offered. Each tool's cache is offered one at a time.

## Where does the time go

```bash
ame dev profile -- ./server --port 8080
ame dev profile -- python3 -X perf app.py
```

Runs the command under `perf` and opens a flame graph in the browser: the wider a bar, the more time was spent there.
It samples your own program only. `--keep` keeps perf's data beside the page.

## Why did it crash

When a program of one of your projects crashes, the clock's pill names it, with the top of its stack, the stack trace
and a debugger one click away.

[Control](control.md)'s **System** page turns the card off and on too.

```bash
ame dev crash off                     # or on
ame dev crash last                    # the crashes still known
ame dev crash trace                   # the newest stack trace
ame dev crash debug 4242              # gdb on that crash
```

With crash dumps off (`ame security no-coredumps on`) there is no stack and no debugger. The program's environment and
command line, which can hold passwords, are never read. gdb asks before it fetches symbols from Fedora's server.

## Answers in search

Type or paste in the search box: a JWT, base64, a Unix time, a UUID, `0xff`, `sha256 some text`, `*/5 * * * *`,
`http 409`, `#ff8800`. Enter copies the answer. What was decoded from a token is copied without entering the clipboard
history, and the clipboard's **Make a new copy** offers **Decode** the same way. A token is never verified, only read.
`ame desktop search dev-answers off` turns it off.

## Saved states of a database

`ame dev service save db before-migration` keeps a database as it is, and `restore` brings it back:
[Services for a project](dev-services.md#saved-states).

See also: [Virtual machines and tools on demand](dev-tools.md), [Projects
containers and your phone](dev-projects.md).,
