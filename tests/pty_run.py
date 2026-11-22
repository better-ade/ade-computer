"""pty_run.py: run a command for the launcher tests with a known terminal situation, whatever runs the tests.

  pty_run.py --no-tty CMD...
      CMD in a new session with no controlling terminal, so it cannot open /dev/tty (as in CI, and also when the
      suite is run at a real terminal). Its stdin, stdout and stderr are the caller's. Exits with CMD's code.
  pty_run.py --answer TEXT --expect PROMPT CMD...
      CMD on a new pseudo-terminal (its controlling terminal). When its output shows PROMPT, TEXT and a newline are
      typed. Prints everything CMD showed on the terminal and exits with CMD's code (124 when it does not finish in 20s).
"""
import os
import pty
import select
import signal
import sys
import time


def no_tty(cmd):
    pid = os.fork()
    if pid == 0:
        signal.signal(signal.SIGPIPE, signal.SIG_DFL)
        os.setsid()
        try:
            os.execvp(cmd[0], cmd)
        except OSError as e:
            sys.stderr.write("pty_run: %s\n" % e)
            os._exit(127)
    _, status = os.waitpid(pid, 0)
    return os.waitstatus_to_exitcode(status)


def answer(text, prompt, cmd):
    pid, fd = pty.fork()
    if pid == 0:
        signal.signal(signal.SIGPIPE, signal.SIG_DFL)
        try:
            os.execvp(cmd[0], cmd)
        except OSError as e:
            sys.stderr.write("pty_run: %s\n" % e)
            os._exit(127)
    out, sent, end = b"", False, time.time() + 20
    while time.time() < end:
        r, _, _ = select.select([fd], [], [], 0.2)
        if r:
            try:
                chunk = os.read(fd, 4096)
            except OSError:
                break
            if not chunk:
                break
            out += chunk
        if not sent and prompt.encode() in out:
            os.write(fd, text.encode() + b"\n")
            sent = True
    else:
        os.kill(pid, 9)
        os.waitpid(pid, 0)
        sys.stdout.write(out.decode("utf-8", "replace"))
        return 124
    _, status = os.waitpid(pid, 0)
    sys.stdout.write(out.decode("utf-8", "replace"))
    return os.waitstatus_to_exitcode(status)


def main():
    a = sys.argv[1:]
    if a[:1] == ["--no-tty"] and len(a) > 1:
        return no_tty(a[1:])
    if len(a) > 4 and a[0] == "--answer" and a[2] == "--expect":
        return answer(a[1], a[3], a[4:])
    sys.stderr.write(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main())
