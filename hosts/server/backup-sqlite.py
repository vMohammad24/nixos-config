
import os
import sqlite3
import stat
import sys
import time
from contextlib import closing
from pathlib import Path


def integrity(db):
    try:
        return db.execute("PRAGMA quick_check(1)").fetchone() == ("ok",)
    except sqlite3.OperationalError as error:
        if not str(error).startswith(("no such collation sequence:", "no such function:",
                                      "unknown function:", "no such module:")):
            raise
        db.execute("SELECT count(*) FROM sqlite_schema").fetchone()
        return None
    except sqlite3.DatabaseError as error:
        if error.sqlite_errorcode & 255 != sqlite3.SQLITE_CORRUPT:
            raise
        return False


def snapshot(source, target):
    started = time.monotonic()

    def progress(status, remaining, total):
        if time.monotonic() - started > 600:
            raise TimeoutError(f"SQLite backup timed out for {source}")

    target.parent.mkdir(parents=True, exist_ok=True)
    with closing(sqlite3.connect(source.as_uri() + "?mode=ro", uri=True)) as db:
        with closing(sqlite3.connect(target)) as copy:
            db.backup(copy, pages=1024, progress=progress)
            valid = integrity(copy)
            if valid is None:
                print(f"Only checked the schema for {source} (custom SQLite extension)")
            elif not valid and integrity(db) is not False:
                raise ValueError(f"SQLite snapshot differs from healthy source {source}")
    metadata = source.stat()
    os.chown(target, metadata.st_uid, metadata.st_gid)
    target.chmod(stat.S_IMODE(metadata.st_mode) & 0o777)
    return valid is not False


def fail_on_error(error):
    raise error


def prepare(destination, roots):
    damaged = 0
    destination.mkdir(mode=0o700)
    with (destination.parent / "sqlite-excludes").open("x") as excludes:
        for root in roots:
            if not root.is_dir() or root.is_symlink():
                raise ValueError(f"Missing or indirect service state directory {root}")
            for directory, _, files in root.walk(on_error=fail_on_error):
                for name in files:
                    if not name.lower().endswith((".db", ".sqlite", ".sqlite3")):
                        continue
                    source = directory / name
                    if source.is_symlink() or not source.is_file():
                        continue
                    with source.open("rb") as db:
                        if db.read(16) != b"SQLite format 3\x00":
                            continue
                    if any(char in str(source) for char in "\r\n$*?[]\\"):
                        raise ValueError(f"Unsupported Restic pattern characters in {source}")
                    relative = source.relative_to("/")
                    target = destination / relative
                    if not snapshot(source, target):
                        quarantined = destination / ".damaged" / relative
                        quarantined.parent.mkdir(parents=True, exist_ok=True)
                        target.rename(quarantined)
                        print(f"SQLite integrity failure on source and copy: {source}", flush=True)
                        damaged += 1
                    for suffix in ("", "-shm", "-wal", "-journal"):
                        print(f"{source}{suffix}", file=excludes)
    return damaged


if __name__ == "__main__":
    os.umask(0o077)
    count = prepare(Path(sys.argv[1]), [Path(arg) for arg in sys.argv[2:]])
    Path("/var/tmp/sqlite-damaged-count").write_text(f"{count}\n")
