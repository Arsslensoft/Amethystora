# A project won't build or run here

## Symptom

A build, a dev server, a test run, a compose file or a dev container fails on this computer and works elsewhere:
"too many open files", "no space left" from a watcher, "address already in use", a mounted folder the container may
not read, "Cannot connect to the Docker daemon", a missing `.h` file, or a debugger that cannot attach.

## Look

On the developer image, run `ame dev doctor` in the project's folder. It reads only, and each finding names one of the
causes below. `amethystora-doctor --only dev-ID` runs one check again after a fix, from the same folder.
`ame dev ports` says which program holds a port.

## Causes on Amethystora

1. **dev-watchers**: the account's file watchers are nearly used up, so a dev server or an editor stops seeing changes.
2. **dev-ports**: a port the project's compose file or `.env` asks for is taken, often by a service of
   `ame dev service` or by the project's own earlier run.
3. **dev-low-port**: a port below 1024. Containers here belong to your account and cannot take one.
4. **dev-bind-label**: a folder of this computer mounted in a container without `:Z` or `:z`. SELinux refuses it.
5. **dev-docker-socket**: a tool (Testcontainers, a compose file that mounts the socket) wants Docker's socket. It is
   off until asked for, and `DOCKER_HOST` is not set.
6. **dev-headers**: the image ships no development headers for this library. Build in a container.
7. **dev-tmp**: `/tmp` lives in memory and is nearly full.
8. **dev-cpuset**: the project pins processors, which a container without root cannot do here.
9. **dev-ptrace**: `kernel.yama.ptrace_scope` is 1: a debugger attaches only to what it started.
10. **dev-perf**: `perf_event_paranoid` is 2: whole-system and kernel samples are refused.
11. **dev-files**: the shell allows 1024 open files.

## Fix

- **Watchers.** Close what watches large folders (a second editor, a dev server left running), or leave
  `node_modules` and build folders out in the tool's watch settings.
- **Ports.** Stop the other program, or give the project another port. `ame dev service add postgres --port 5433`
  makes a second database beside the first.
- **Low port.** Publish it on a higher one (`8080:80`).
- **Mounts.** Add `:Z` to a folder only one container uses, `:z` to one several share. Never on your whole home.
- **Docker's socket.** `ame dev docker on`, after saying what it opens: anything that reaches the socket runs
  containers as you. `ame dev docker off` closes it again.
- **Headers.** `ame pkg` makes a container with the library's `-devel` package, or use the project's dev container.
- **/tmp.** `TMPDIR=/var/tmp` for the build, or clear what is left there.
- **cpuset.** Remove the `cpuset` line or `--cpuset-cpus` argument.
- **Debugger.** Start the program from the debugger (`gdb --args`, the editor's Run). Do not lower `ptrace_scope`.
- **perf.** `ame dev profile -- COMMAND` samples your own program and draws it.
- **Open files.** `ulimit -n 65536` in that shell before the build.

## Do not

- Do not turn SELinux off, run the containers as root, or lower `ptrace_scope` or `perf_event_paranoid` for good.
