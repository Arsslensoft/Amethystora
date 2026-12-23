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
