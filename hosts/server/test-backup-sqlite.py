import runpy
import sqlite3
import sys
from contextlib import closing
from pathlib import Path
from tempfile import TemporaryDirectory

prepare = runpy.run_path(sys.argv[1])["prepare"]
with TemporaryDirectory() as directory:
    work = Path(directory)
    state = work / "state"
    state.mkdir()
    live = state / "live.db"
    bad = state / "bad.sqlite"
    output = work / "restic-sqlite"
    with closing(sqlite3.connect(bad)) as db:
        db.execute("CREATE TABLE bad (value INTEGER)")
        page_size = db.execute("PRAGMA page_size").fetchone()[0]
        root = db.execute("SELECT rootpage FROM sqlite_schema WHERE name='bad'").fetchone()[0]
        db.execute("INSERT INTO bad VALUES (-1)")
        db.commit()
    with bad.open("r+b") as file:
        file.seek(page_size * (root - 1))
        file.write(bytes(1))
    with closing(sqlite3.connect(live)) as db:
        db.execute("PRAGMA journal_mode = WAL")
        db.execute("CREATE TABLE items (value INTEGER)")
        db.execute("INSERT INTO items VALUES (123)")
        db.commit()
        assert prepare(output, [state]) == 1
        with closing(sqlite3.connect(output / live.relative_to("/"))) as copy:
            assert copy.execute("SELECT value FROM items").fetchone() == (123,)
    assert not (output / bad.relative_to("/")).exists()
    assert (output / ".damaged" / bad.relative_to("/")).is_file()
    excluded = (work / "sqlite-excludes").read_text().splitlines()
    for source in (live, bad):
        for suffix in ("", "-shm", "-wal", "-journal"):
            assert f"{source}{suffix}" in excluded
