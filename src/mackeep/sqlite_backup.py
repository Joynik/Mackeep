"""Create a standalone SQLite snapshot in the transaction workspace."""

import os
import sqlite3
import subprocess
import sys
import time
from contextlib import closing
from pathlib import Path

from .config import ConfigError

SUFFIXES = ("-wal", "-shm", "-journal")
SIGNATURE = b"SQLite format 3\0"


def check_closed(database: str) -> None:
    """Refuse restore while the destination is open in a local application."""
    paths = [p for p in [database, *(database + s for s in SUFFIXES)] if os.path.exists(p)]
    if not paths:
        return
    if sys.platform == "darwin":
        result = subprocess.run(
            ["/usr/sbin/lsof", "-t", "-nP", "--", *paths],
            capture_output=True,
            check=False,
        )
        if result.returncode == 1 and not result.stdout and not result.stderr:
            return
        if not result.stdout:
            raise ConfigError(f"Cannot check whether SQLite is open: {database}")
    elif sys.platform.startswith("linux"):
        files = {(st.st_dev, st.st_ino) for st in map(os.stat, paths)}
        for fd in Path("/proc").glob("[0-9]*/fd/*"):
            try:
                st = fd.stat()
            except OSError:
                continue
            if (st.st_dev, st.st_ino) in files:
                break
        else:
            return
    else:
        raise ConfigError(f"Cannot check whether SQLite is open: {database}")
    raise ConfigError(f"Close the application before restoring SQLite: {database}")


def snapshot(source: str, destination: str, *, restoring: bool) -> None:
    """Include committed WAL pages and validate the private copy before installation."""
    src = Path(source)
    with src.open("rb") as stream:
        if stream.read(len(SIGNATURE)) != SIGNATURE:
            raise ConfigError(f"Invalid SQLite database: {source}")
    uri = src.as_uri() + "?mode=ro"
    if restoring:
        if any(os.path.exists(source + suffix) for suffix in SUFFIXES):
            raise ConfigError(f"Expected a standalone SQLite snapshot: {source}")
        uri += "&immutable=1"
    deadline = time.monotonic() + 30
    fewest_remaining: int | None = None

    def progress(status: int, remaining: int, total: int) -> None:
        nonlocal deadline, fewest_remaining
        if status == sqlite3.SQLITE_OK and (
            fewest_remaining is None or remaining < fewest_remaining
        ):
            fewest_remaining = remaining
            deadline = time.monotonic() + 30
        if time.monotonic() > deadline and status != sqlite3.SQLITE_DONE:
            raise ConfigError(f"SQLite backup timed out: {source} ({remaining}/{total} pages)")

    try:
        with (
            closing(sqlite3.connect(uri, uri=True)) as original,
            closing(sqlite3.connect(destination)) as copy,
        ):
            original.backup(copy, pages=256, progress=progress)
            copy.execute("PRAGMA journal_mode=DELETE").fetchone()
            if copy.execute("PRAGMA quick_check").fetchall() != [("ok",)]:
                raise ConfigError(f"SQLite integrity check failed: {source}")
    except sqlite3.Error as exc:
        raise ConfigError(f"SQLite backup failed for {source}: {exc}") from exc
    os.chmod(destination, 0o600)
