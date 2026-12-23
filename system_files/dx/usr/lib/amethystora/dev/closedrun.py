"""What ame's helpers that start the closed run share: waiting for it through Ctrl+C, ending on a closed terminal or a stop
as on any other end, a time limit that lets the run clean up, their folders, and ~/Captures.

A helper that is killed outright runs none of this: its folders are named amethystora-NAME-PID-..., which the next closed
run removes once that process is gone (closed_run.rs, sweep_stages)."""

import os
import re
import signal
import subprocess
import tempfile

NO_BACKUP = ".amethystora-no-backup"
ENDINGS = (signal.SIGHUP, signal.SIGTERM)


class Ended(BaseException):
    """The terminal closed (SIGHUP) or the helper was told to stop (SIGTERM). Not an Exception, so that no `except` for a
    failure swallows it: every `finally` runs and every temporary folder goes."""


def _end(number, _frame):
    # Once: a second one must not interrupt the clean-up
    for other in ENDINGS:
        signal.signal(other, signal.SIG_IGN)
    raise Ended(number)


def entry(main, argv):
    """A helper's main, whose exit status this returns, ended by a signal as by any other way"""
    for number in ENDINGS:
        if signal.getsignal(number) != signal.SIG_IGN:  # nohup
            signal.signal(number, _end)
    try:
        return main(argv)
    except Ended as ended:
        return 128 + ended.args[0]
    except (KeyboardInterrupt, EOFError):
        return 130


def _stop(process):
    """TERM first: the closed run passes it on and takes its folders away. KILL only if it does not go"""
    process.terminate()
    try:
        process.wait(10)
    except subprocess.TimeoutExpired:
        process.kill()


def wait_through(command, **options):
    """Run the closed run and wait: Ctrl+C is the held program's to answer, never a reason to kill the run under it (a
    handler, unlike ignoring, is not inherited)"""
    before = signal.signal(signal.SIGINT, lambda *_: None)
    try:
        with subprocess.Popen(command, **options) as process:
            try:
                process.wait()
            except Ended:
                _stop(process)
                raise
        return process
    finally:
        signal.signal(signal.SIGINT, before)


def bounded(command, timeout):
    """(exit status, standard output as text) of a run that reads a stranger's file, or (None, "") past TIMEOUT seconds"""
    with subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                          text=True, errors="replace") as process:
        try:
            out, _ = process.communicate(timeout=timeout)
        except subprocess.TimeoutExpired:
            _stop(process)
            return None, ""
        except BaseException:
            _stop(process)
            raise
    return process.returncode, out


def folder(parent, name):
    """A temporary folder of this run's own, gone at its end"""
    return tempfile.TemporaryDirectory(dir=parent, prefix=f"amethystora-{name}-{os.getpid()}-")


def captures():
    """~/Captures, 0700 and left out of backups: what a capture holds, a program's TLS keys among it, gets no second copy.
    A folder of that name with other things in it is the person's own, and is left in their backups."""
    path = os.path.join(os.path.expanduser("~"), "Captures")
    os.makedirs(path, mode=0o700, exist_ok=True)
    ours = re.compile(r"\.pcap(ng)?$")
    if all(name == NO_BACKUP or ours.search(name) for name in os.listdir(path)):
        try:
            os.close(os.open(os.path.join(path, NO_BACKUP), os.O_WRONLY | os.O_CREAT | os.O_NOFOLLOW, 0o600))
        except OSError:
            pass
    return path
