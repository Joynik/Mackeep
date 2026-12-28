"""Exercise the wizard protocol against real backup snapshots."""

import io
import json
import os
import signal
import sqlite3
from contextlib import closing
from pathlib import Path
from unittest.mock import patch

import pytest

from mackeep.projects import ProjectStore
from mackeep.transaction import Transaction
from tests.test_audit_regressions import definition, run, setup


def request(capsys, data, *, execute=False, fail=False, archive=None):
    """Send the same JSON document as the desktop application."""
    capsys.readouterr()
    args = ["--json", "restore", "--selection", "--force" if execute else "--dry-run"]
    if archive:
        args.append("--archive=" + archive)
    with patch("sys.stdin", io.StringIO(json.dumps(data))):
        status = run(*args)
    output = capsys.readouterr()
    assert (status != 0) == fail, output
    rows = [json.loads(row) for row in output.out.splitlines()]
    if fail:
        assert rows[-1]["error"]["message"]
    return rows if execute else rows[0]


def confirmed(capsys, data, archive=None):
    """Execute only the reviewed actions."""
    preview = request(capsys, data, archive=archive)
    return dict(data, confirmation=preview["summary"]["action_digest"])


@pytest.fixture
def snapshot(home):
    """Prepare files in a directory plus local-only data."""
    backup = setup(home, "app")
    folder = home / "app"
    folder.mkdir()
    for name in ["a", "b"]:
        (folder / name).write_text("saved " + name)
    assert run("--force", "backup") == 0
    for name in ["a", "b", "other"]:
        (folder / name).write_text("local")
    return backup


def test_selected_leaf_preserves_siblings_and_selection(home, snapshot, capsys):
    config = (home / ".mackeep.cfg").read_bytes()
    catalog = request(capsys, {"catalog": True})
    assert [item["id"] for item in catalog["items"]] == ["audit"]
    assert {item["path"] for item in catalog["items"][0]["files"]} == {"app/a", "app/b"}
    data = confirmed(capsys, {"files": {"audit": ["app/a"]}, "policy": "replace"})
    assert (home / "app/a").read_text() == "local"
    events = request(capsys, data, execute=True)
    assert events[-1]["files"] == 1
    assert (home / "app/a").read_text() == (snapshot / "app/a").read_text()
    assert (home / "app/b").read_text() == (home / "app/other").read_text() == "local"
    assert (home / ".mackeep.cfg").read_bytes() == config


@pytest.mark.usefixtures("snapshot")
def test_conflicts_and_stale_confirmation(home, capsys):
    data = {"files": {"audit": ["app/a", "app/b"]}, "policy": "ask"}
    request(capsys, confirmed(capsys, data), execute=True, fail=True)
    data["decisions"] = {str(home / "app/a"): True, str(home / "app/b"): False}
    approved = confirmed(capsys, data)
    (home / "app/a").write_text("edited again")
    request(capsys, approved, execute=True, fail=True)
    assert (home / "app/a").read_text() == "edited again"
    request(capsys, confirmed(capsys, data), execute=True)
    assert (home / "app/a").read_text() == "saved a"
    assert (home / "app/b").read_text() == "local"


@pytest.mark.usefixtures("snapshot")
def test_missing_only_and_destination(home, capsys):
    target = home / "export"
    target.mkdir()
    (target / "app").mkdir()
    (target / "app/a").write_text("keep")
    data = {"files": {"audit": ["app/a", "app/b"]}, "policy": "missing", "destination": str(target)}
    ready = confirmed(capsys, data)
    assert not (target / "app/b").exists()
    request(capsys, ready, execute=True)
    assert (target / "app/a").read_text() == "keep"
    assert (target / "app/b").read_text() == "saved b"
    assert (home / "app/b").read_text() == "local"


def test_projects_and_apps_across_archives(home, capsys):
    setup(home, "app", "[projects]\nenabled = true\n[versions]\nenabled = true\n")
    root = home / "work"
    root.mkdir()
    store = ProjectStore(str(home / ".mackeep.cfg"))
    store.update({"name": "Work", "root": str(root), "files": ["."]})
    project = "project:" + store.load()[0]["id"]
    for value in ["one", "two"]:
        (root / "code").write_text(value)
        (home / "app").write_text(value)
        assert run("--force", "backup") == 0
    archive = next((home / "storage/Mackeep.versions").glob("*.tar.gz")).name
    assert run("versions", "prepare", archive) == 0
    (root / "local").write_text("keep")
    files = {"audit": ["app"], project: ["Project/Work/code"]}
    data = confirmed(capsys, {"files": files, "policy": "replace"}, archive)
    request(capsys, data, execute=True, archive=archive)
    assert (home / "app").read_text() == (root / "code").read_text() == "one"
    assert (root / "local").read_text() == "keep"


def test_reject_unsafe_or_excluded_paths(home, snapshot, capsys):
    data = {"files": {"audit": ["app/a"]}, "policy": "replace"}
    for invalid in [{}, {"audit": []}, {"audit": ["../outside"]}, {"other": ["app/a"]}]:
        request(capsys, dict(data, files=invalid), fail=True)
    request(capsys, dict(data, destination=str(snapshot)), fail=True)
    definition(home, "app", "app/a")
    request(capsys, data, fail=True)
    definition(home, "app")
    (home / "app").rename(home / "outside")
    (home / "app").symlink_to(home / "outside")
    request(capsys, data, fail=True)
    assert (home / "outside/a").read_text() == "local"


@pytest.mark.usefixtures("snapshot")
def test_failed_second_commit_rolls_back_first_and_preserves_siblings(home, capsys):
    data = confirmed(capsys, {"files": {"audit": ["app/a", "app/b"]}, "policy": "replace"})
    replace = os.replace

    def fail_second(source, target):
        if os.path.basename(source) == "new" and target == str(home / "app/b"):
            raise OSError("simulated commit error")
        return replace(source, target)

    with patch("mackeep.transaction.os.replace", fail_second):
        events = request(capsys, data, execute=True, fail=True)
    assert "simulated commit error" in events[-1]["error"]["message"]
    assert {p.name: p.read_text() for p in (home / "app").iterdir()} == {
        "a": "local",
        "b": "local",
        "other": "local",
    }


@pytest.mark.usefixtures("snapshot")
def test_cancel_during_staging_does_not_install_partial_files(home, capsys):
    data = confirmed(capsys, {"files": {"audit": ["app/a", "app/b"]}, "policy": "replace"})
    prepare = Transaction.prepare

    def interrupt(self, destination, build):
        prepare(self, destination, build)
        signal.raise_signal(signal.SIGUSR1)

    with patch.object(Transaction, "prepare", interrupt):
        events = request(capsys, data, execute=True, fail=True)
    assert all(event.get("event") != "done" for event in events)
    assert (home / "app/a").read_text() == (home / "app/b").read_text() == "local"
    assert not list((home / "app").glob(".mackeep-*"))


def test_empty_directory_nested_link_and_shared_file(home, capsys):
    setup(home, "app")
    definition(home, "app/a", name="another")
    with (home / ".mackeep.cfg").open("a") as stream:
        stream.write("another\n")
    folder = home / "app"
    folder.mkdir()
    (folder / "empty").mkdir()
    (folder / "a").write_text("saved")
    (folder / "link").symlink_to("a")
    assert run("--force", "backup") == 0
    (folder / "a").write_text("changed")
    (folder / "link").unlink()
    (folder / "empty").rmdir()
    files = {"audit": ["app/empty", "app/link", "app/a"], "another": ["app/a"]}
    data = confirmed(capsys, {"files": files, "policy": "replace"})
    events = request(capsys, data, execute=True)
    assert sum(row.get("files", 0) for row in events) == 3
    assert (folder / "link").readlink() == Path("a")
    assert (folder / "empty").is_dir()
    assert (folder / "a").read_text() == "saved"


def test_selective_database_restore_rejects_journals(home, capsys):
    setup(home, "app")
    with (home / ".mackeep/audit.cfg").open("a") as stream:
        stream.write("[sqlite_databases]\napp/data.db\n")
    (home / "app").mkdir()
    database = home / "app/data.db"
    with closing(sqlite3.connect(database)) as db:
        db.execute("CREATE TABLE items (value)")
        db.execute("INSERT INTO items VALUES (42)")
        db.commit()
    assert run("--force", "backup") == 0
    database.unlink()
    data = {"files": {"audit": ["app/data.db"]}, "policy": "replace"}
    journal = home / "app/data.db-wal"
    journal.write_text("keep")
    request(capsys, data, fail=True)
    assert journal.read_text() == "keep"
    journal.unlink()
    request(capsys, confirmed(capsys, data), execute=True)
    with closing(sqlite3.connect(database)) as db:
        assert db.execute("SELECT * FROM items").fetchall() == [(42,)]


@pytest.mark.usefixtures("snapshot")
def test_cancel_export_cleans_created_directories_only(home, capsys):
    target = home / "export"
    target.mkdir()
    (target / "untouched").mkdir()
    data = confirmed(
        capsys, {"files": {"audit": ["app/a"]}, "policy": "replace", "destination": str(target)}
    )
    with patch("mackeep.selective.shutil.copy2", side_effect=OSError("out of space")):
        request(capsys, data, execute=True, fail=True)
    assert list(target.iterdir()) == [target / "untouched"]


def test_selective_restore_respects_external_permission(home, tmp_path_factory, capsys):
    external = tmp_path_factory.mktemp("outside") / "external"
    assert not external.is_relative_to(home)
    external.write_text("saved")
    setup(home, str(external), "[security]\nallow_external_paths = true\n")
    assert run("--force", "backup") == 0
    external.write_text("changed")
    key = ".mackeep-external" + str(external)
    data = {"files": {"audit": [key]}, "policy": "replace"}
    ready = confirmed(capsys, data)
    setup(home, str(external))
    request(capsys, ready, execute=True, fail=True)
    assert external.read_text() == "changed"
