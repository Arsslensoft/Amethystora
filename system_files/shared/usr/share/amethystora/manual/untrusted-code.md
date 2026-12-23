# Running code you do not trust

A project you just cloned, a stranger's pull request, a script from a web page, a file somebody sent. The developer
image runs them held: they can work in their own folder and nothing else of yours.

```bash
ame dev run-closed -- npm test
```

## A stranger's project cannot read your SSH keys

Run it this way and your SSH keys, tokens and passwords are not there for it.

- **Its folder.** The one you are in (or `--project DIR`) is writable. The rest of your home is not there: no SSH or
  signing keys, no browsers, no tokens, no other project.
- **No network**, unless you say so: `--net list` reaches package registries and code hosts and nothing else,
  `--net open` a network of its own, `--net slow:train`, `3g`, `lossy` or `edge` a bad one.
- **Not what runs later.** Git's hooks and settings, and the files your editor and agents run by themselves, cannot
  be changed from inside.

It is the same hold as an [agent's sandbox](agent-sandbox.md), and it is a hold, not a virtual machine: a flaw in the
system's kernel would get past it. For something you know is hostile, use a virtual machine.

`--local 5432` (with `--net open` or a slow one) lets it reach that port of this computer. `--then-offline -- npm ci --then npm test` downloads with
the network and then tests with none.

## Look before you run

```bash
ame security inspect                  # what this folder would run by itself
ame security inspect-script URL       # download a script, say what it would do, then offer to run it held
ame security dissect FILE             # take a file apart without running it
```

`inspect` runs nothing. It lists tasks an editor starts on opening the folder, install and build scripts, agent
settings, and links that lead outside. In Files, right-click a folder and pick **Scripts, What would this run?**.

## A pull request

```bash
ame dev try https://github.com/owner/repo/pull/12
ame dev try run -- npm test
ame dev try end
```

It is fetched into a clone of its own with your own git login, without running its hooks, and everything after that
is held. `end` deletes the clone and what it downloaded.

## Installs that cannot read your keys

`npm install`, `pip install` and `cargo build` run other people's code, which could steal your tokens and SSH keys.
Turn this on to stop that:

```bash
ame dev install-guard on
```

In new terminals, `npm`, `pnpm`, `yarn`, `pip`, `uv`, `cargo`, `gem`, `bundle`, `composer` and `go` then install and
build held. When a download is refused, you are asked whether to allow that host once. An install for your whole
account (`npm -g`, `cargo install`) cannot be held, so it asks first. A tool that needs a secret gets one from your
[vault](vault-secrets.md): `npm publish --with-token NODE_AUTH_TOKEN=npm-token`.

An editor that starts a package manager itself is not covered.

## See what it does

```bash
ame security watch-run -- ./installer      # every file, program and host it reached for
ame security capture -- curl example.org   # only this program's packets, for Wireshark
```

`watch-run` marks the secrets it asked for and did not get. `capture` records nothing of your other programs.

## See the requests your program sends

```bash
ame dev https -- node app.js               # a proxy made for this run, with a page of requests
ame dev https --keys -- curl example.org   # no proxy: the capture with the TLS keys in it
```

The proxy signs with an authority made in memory, trusted by that one program, and gone when the run ends; the
system and your browsers never learn it. With `--keys`, the file in `~/Captures` can be read by whoever gets it.
The proxy is downloaded on first use, after asking.

## A bad network

```bash
ame dev slow 3g --port 5432 -- npm test
```

Only that program is slow. `--port` names a service of this computer it should reach, slowly too.

See also: [Developer mode](developer.md), [Untrusted files and known holes](security-tools.md),
[Checking a download](security-downloads.md), [The security lab](security-lab.md).
