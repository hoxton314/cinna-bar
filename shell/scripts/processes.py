"""Linux process stats. Identify processes by PID and start tick across refreshes."""
import os
from pathlib import Path
import signal
import time

TICKS = os.sysconf("SC_CLK_TCK")
PAGE = os.sysconf("SC_PAGE_SIZE") / 1048576


def read_process(path):
    line = (path / "stat").read_text(errors="replace")
    name, fields = line.split("(", 1)[1].rsplit(")", 1)
    fields = fields.split()  # field 3 is the state
    return name, fields[19], int(fields[11]) + int(fields[12]), int(fields[21]) * PAGE


class Processes:
    def __init__(self):
        self.last = {}
        self.when = 0

    def snapshot(self):
        now = time.monotonic()
        current = {}
        rows = []
        for path in Path("/proc").glob("[0-9]*"):
            try:
                name, start, ticks, rss = read_process(path)
                owned = path.stat().st_uid == os.getuid()
            except (OSError, ValueError, IndexError):
                continue
            pid = int(path.name)
            if rss <= 0:
                continue
            key = (pid, start)
            current[key] = ticks
            cpu = (ticks - self.last.get(key, ticks)) * 100 / TICKS / max(now - self.when, 0.01)
            rows.append(dict(key=f"{pid}:{start}", name=name, pid=pid, start=start, cpu=round(cpu, 1),
                             ram=round(rss, 1), owned=owned and pid not in (1, os.getpid(), os.getppid())))
        self.last, self.when = current, now
        return rows

    def terminate(self, pid, start):
        if (pid, start) not in self.last or pid in (1, os.getpid(), os.getppid()):
            return False
        path = Path("/proc") / str(pid)
        try:
            fd = os.pidfd_open(pid)
            try:
                if path.stat().st_uid != os.getuid() or read_process(path)[1] != start:
                    return False
                signal.pidfd_send_signal(fd, signal.SIGTERM)
                return True
            finally:
                os.close(fd)
        except (OSError, ValueError, IndexError):
            return False
