"""Exercise SQLite snapshots through the public CLI with isolated files."""

import json
import sqlite3
from contextlib import closing

import pytest

from mackeep_cli.main import main


@pytest.fixture
def database(home, monkeypatch, capsys):
    """Create an application definition and a CLI runner."""
    backup = home / "storage/Mackeep"
    backup.mkdir()
    (home / ".mackeep.cfg").write_text(
        f"[storage]\nengine = file_system\npath = {home / 'storage'}\ndirectory = Mackeep\n"
    )
    (home / ".mackeep").mkdir()
    definition = home / ".mackeep/sqltest.cfg"
    (home / "data").mkdir()
    db = home / "data/main.db"

    def run(*arguments, success=True):
        monkeypatch.setattr("sys.argv", ["mackeep-cli", "--json", "--force", *arguments, "sqltest"])
        code = 0
        try:
            main()
        except SystemExit as exc:
            code = exc.code
        output = capsys.readouterr()
        assert (code == 0) == success, output
        return [json.loads(line) for line in output.out.splitlines()]

    definition.write_text("[application]\nname = SQL Test\n[sqlite_databases]\ndata/main.db\n")
    return db, backup / "data/main.db", definition, run


@pytest.mark.parametrize("parent", [True, False])
def test_live_wal_snapshot(database, parent):
    """Include committed WAL data once and leave uncommitted writes out."""
    db, snapshot, definition, run = database
    if parent:
        with definition.open("a") as stream:
            stream.write("[configuration_files]\ndata\ndata/main.db-wal\n")
    with closing(sqlite3.connect(db)) as live:
        live.execute("PRAGMA journal_mode=WAL")
        live.execute("CREATE TABLE items (value)")
        live.execute("INSERT INTO items VALUES (42)")
        live.commit()
        live.execute("INSERT INTO items VALUES (99)")
        plan = run("--dry-run", "backup")
        assert not snapshot.exists()
        assert "main.db-wal" not in str(plan)
        run("backup")
        assert list(snapshot.parent.iterdir()) == [snapshot]
        with closing(sqlite3.connect(snapshot)) as saved:
            assert saved.execute("SELECT * FROM items").fetchall() == [(42,)]
        run("restore", success=False)
        assert live.execute("SELECT * FROM items").fetchall() == [(42,), (99,)]
    db.write_bytes(b"old")
    for suffix in ("-wal", "-shm", "-journal"):
        db.with_name(db.name + suffix).write_bytes(b"old")
    run("restore")
    assert list(db.parent.iterdir()) == [db]
    with closing(sqlite3.connect(db)) as restored:
        assert restored.execute("SELECT * FROM items").fetchall() == [(42,)]


def test_invalid_snapshot_preserves_previous(database):
    """Neither a corrupt source nor a corrupt snapshot can replace good data."""
    db, snapshot, _, run = database
    with closing(sqlite3.connect(db)) as conn:
        conn.execute("CREATE TABLE items (value)")
    run("backup")
    good = snapshot.read_bytes()
    db.write_bytes(b"invalid")
    run("backup", success=False)
    assert snapshot.read_bytes() == good
    snapshot.write_bytes(b"SQLite format 3\0" + bytes(4096))
    db.write_bytes(good)
    run("restore", success=False)
    assert db.read_bytes() == good


def test_xdg_and_ordinary_files(database, home):
    """Use the XDG root and leave ordinary .db files alone."""
    db, snapshot, definition, run = database
    definition.write_text(
        "[application]\nname = SQL Test\n[configuration_files]\ndata/main.db\n"
        "[xdg_sqlite_databases]\nstore\n"
    )
    db.write_bytes(b"not sqlite")
    (home / ".config").mkdir(exist_ok=True)
    with closing(sqlite3.connect(home / ".config/store")) as conn:
        conn.execute("CREATE TABLE items (value)")
    run("backup")
    assert snapshot.read_bytes() == db.read_bytes()
    assert (snapshot.parents[1] / ".config/store").is_file()


def test_global_switch_uses_regular_copy(database, home):
    """Disabling snapshots leaves the definition intact."""
    db, snapshot, definition, run = database
    with (home / ".mackeep.cfg").open("a") as config:
        config.write("\n[sqlite]\nenabled = false\nextensions = db, xyz\n")
    db.write_bytes(b"ordinary")
    run("backup")
    assert snapshot.read_bytes() == b"ordinary"
    assert "[sqlite_databases]" in definition.read_text()


def test_restore_rollback_keeps_journals(database, monkeypatch):
    """Undo journal removal and restore the previous database after commit failure."""
    import os

    db, _, _, run = database
    with closing(sqlite3.connect(db)) as conn:
        conn.execute("CREATE TABLE items (value)")
    run("backup")
    db.write_bytes(b"old")
    wal = db.with_name(db.name + "-wal")
    wal.write_bytes(b"journal")
    replace = os.replace
    attempted = []

    def fail_install(source, target):
        if str(target) == str(db) and str(source).endswith("/new"):
            attempted.append(True)
            raise OSError("installation failed")
        replace(source, target)

    monkeypatch.setattr(os, "replace", fail_install)
    run("restore", success=False)
    assert attempted
    assert db.read_bytes() == b"old"
    assert wal.read_bytes() == b"journal"


def test_missing_nested_snapshot_keeps_local_database(database):
    """A missing snapshot must not remove local data when replacing a directory."""
    db, snapshot, definition, run = database
    with definition.open("a") as stream:
        stream.write("[configuration_files]\ndata\n")
    snapshot.parent.mkdir()
    db.write_bytes(b"keep")
    run("restore", success=False)
    assert db.read_bytes() == b"keep"


def test_sqlite_symlink_rejected(database):
    """Database headers must not be read through symlinks."""
    db, snapshot, _, run = database
    source = db.parent / "source"
    source.write_bytes(b"untouched")
    db.symlink_to(source)
    run("backup", success=False)
    assert not snapshot.exists()
    assert source.read_bytes() == b"untouched"


def test_excluded_local_database_keeps_its_journals(database):
    """Restoring other files in the folder must preserve excluded SQLite state."""
    db, snapshot, definition, run = database
    with definition.open("a") as stream:
        stream.write("[configuration_files]\ndata\n[exclude]\ndata/main.db\n")
    snapshot.parent.mkdir()
    (snapshot.parent / "other").write_bytes(b"restore")
    db.write_bytes(b"keep")
    wal = db.with_name(db.name + "-wal")
    wal.write_bytes(b"pending")
    run("restore")
    assert db.read_bytes() == b"keep"
    assert wal.read_bytes() == b"pending"
    assert (db.parent / "other").read_bytes() == b"restore"
