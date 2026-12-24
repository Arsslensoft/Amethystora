# Developer features and security (round dev-security)

## Tools for developers (developer image)

- [ ] DEV-01 A secret before a commit. How: `ame dev secrets on`, commit a made-up token in a test repository, then `ame dev secrets off`. Expect: stopped, the file and line named, the value not printed. [changes setting]
- [ ] DEV-02 An identity of work, with the Vault open. How: `ame dev identity add work --email ADDRESS --key VAULT-SSH-KEY --path ~/work`, commit and push in a repository there, `git log --show-signature`, then `ame dev identity remove work`. Expect: signed with the work address and verified; the prompt says `[as work]` there only; the push works with that key. [changes setting]
- [ ] DEV-03 Why won't it work here. How: `ame dev doctor` in a real project with a compose file. Expect: what it names is true, and nothing is missing that stops the build. [safe]
- [ ] DEV-04 Room back. How: `ame dev clean`, tick one folder of a throwaway project. Expect: the sizes are right; only the ticked folder goes. [risky]
- [ ] DEV-05 The crash card. How: `ame security no-coredumps off`, crash a program of a project (`kill -SEGV`), then lock, unlock and crash again. Expect: the pill names it within a few seconds; Stack trace and Debugger each open a terminal. Put `no-coredumps` back. [changes setting]
- [ ] DEV-06 A real token in search. How: paste a service's JWT, press Enter, open the clipboard history. Expect: claims and expiry read; the decoded text is not in the history, and a paired phone does not receive it. [safe]
- [ ] DEV-07 A flame graph. How: `ame dev profile -- PROGRAM` of one that takes a few seconds. Expect: the page opens in the browser and zooms. [safe]
- [ ] DEV-08 A database's state. How: `ame dev service save` and `restore` on a PostgreSQL with data. Expect: the tables come back; the service runs again. [changes setting]

## Running code that is not trusted (developer image)

Walk on a real machine running the developer image, as a person would. The spec is
`amethystora-plans/dev-security/spec-dev.md` ("The closed run", D2, D5, D9) and `spec-security-tools.md` (S1, S9, S10,
S11, S13). Mark each line as the other files do: `→ PASS`, `→ FAIL: what was seen`.

- [ ] DS-CLOSED-01 Held. How: in a cloned project, `ame dev run-closed -- bash`, then `ls ~/.ssh ~/.mozilla`, `echo x > ~/x`, `getent hosts example.org`, `exit`. Expect: both folders empty or missing, the write refused or gone after the run, no name resolves; Ctrl+C inside stops the program, not the terminal.
- [ ] DS-CLOSED-02 A pull request. How: `ame dev try` with the address of a public pull request, then `run --then-offline -- npm ci --then npm test` on a Node project, then `end`. Expect: what would run by itself is listed before anything runs; the second part has no network; after `end` nothing under `~/.cache/amethystora/try`.
- [ ] DS-CLOSED-03 Install guard. How: `ame dev install-guard on`, new terminal, `npm install` in a project, `pip install requests` in its virtual environment, `cargo build`. Expect: each says it is held and succeeds; a registry of your company's is refused and offered once; `install-guard off` and a new terminal: plain `npm`.
- [ ] DS-CLOSED-04 HTTPS. How: `ame dev https -- curl -s https://example.org`, open the page it prints; then `ame dev https --keys --wireshark -- curl -s https://example.org`. Expect: the request on the page; in Wireshark the HTTP/2 request is readable; Firefox never learns the authority; `ls $XDG_RUNTIME_DIR` holds nothing of the run afterwards.
- [ ] DS-CLOSED-05 Capture and watch. How: `ame security capture -- curl -s https://example.org` while music streams; `ame security watch-run -- sh -c 'cat ~/.ssh/id_ed25519; curl https://example.org'`. Expect: the capture holds only curl's traffic; the report names the key it asked for and the host.
- [ ] DS-CLOSED-06 Look before. How: `ame security inspect` on a project with a `.vscode/tasks.json` that runs on folder open; Files, right-click it, Scripts, What would this run?. Expect: the task is listed; nothing ran.
- [ ] DS-CLOSED-07 Dissect. How: `ame security dissect` on a PDF with a link and on a Windows installer. Expect: the first run asks for the tools container; type, addresses and sections are listed; nothing runs.
- [ ] DS-CLOSED-08 Off is nothing. How: with no command of these running, `ps -ef | grep -E 'pasta|bwrap|mitm'`, `systemctl --user list-units 'amethystora*'`. Expect: nothing of this feature; `type npm` says a file, not a function.
