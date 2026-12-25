"""Regression scenarios from the full backup audit."""

import json
import sqlite3
from unittest.mock import patch

import pytest

from mackeep import library
from mackeep.config import ConfigError
from mackeep.projects import ProjectStore
from tests.test_audit_regressions import definition, run, setup


@pytest.mark.parametrize("change", ["exclude", "disable", "invalid", "settings"])
def test_protect_existing_snapshot(home, change):
    root = setup(home)
    (home / "app").write_text("only copy")
    if change in {"disable", "exclude"}:
        assert run("--force", "link", "install", "audit") == 0
    assert run("--force", "backup") == 0
    config = home / ".mackeep.cfg"
    if change == "disable":
        config.write_text(config.read_text().replace("audit\n", ""))
    elif change == "exclude":
        definition(home, "app", "app")
    elif change == "invalid":
        (home / ".mackeep/audit.cfg").write_text("malformed")
    else:
        config.write_text(config.read_text() + "[exclude]\n/absolute\napp\n")
    result = run("--json", "backup")
    assert (root / "app").read_text() == "only copy"
    if change in {"invalid", "settings"}:
        assert result == 1


def test_excluded_folder_cannot_be_replaced_by_nested_file(home):
    setup(home)
    folder = home / "app/cache"
    folder.parent.mkdir()
    folder.write_text("file")
    assert run("--force", "backup") == 0
    folder.unlink()
    folder.mkdir()
    (folder / "only").write_text("local")
    definition(home, "app", "app/cache/")
    assert run("--dry-run", "restore") == 1
    assert run("--force", "restore") == 1
    assert (folder / "only").read_text() == "local"


def test_recovery_nested_in_replacement(home):
    root = setup(home)
    (home / "app").mkdir()
    assert run("--force", "backup") == 0
    previous = root / "app/.mackeep-abcd/previous"
    previous.parent.mkdir()
    previous.write_text("saved")
    assert run("--force", "backup") == 1
    assert previous.read_text() == "saved"


def test_template_transfer_keeps_effective_precedence(home):
    setup(home)
    store = ProjectStore(str(home / ".mackeep.cfg"))
    pid = store.update({"name": "Demo", "root": str(home)})[0]["id"]
    for name, pattern in [("A", "*.txt"), ("B", "!keep.txt")]:
        store.update({"name": name, "exclude": [pattern], "projects": [pid]}, template=True)
    tid = store.catalog()["templates"][1]["id"]
    store.update(None, tid, template=True, transfer=True)
    assert store.load()[0]["exclude"] == ["*.txt", "!keep.txt"]


@pytest.mark.parametrize("action", ["backup", "restore"])
def test_visible_removal_for_empty_folder(home, capsys, action):
    setup(home)
    folder = home / "app"
    folder.mkdir()
    child = folder / "child"
    if action == "backup":
        child.touch()
    assert run("--force", "backup") == 0
    if action == "backup":
        child.unlink()
    else:
        child.touch()
    capsys.readouterr()
    assert run("--json", "--dry-run", action, "audit", "--detail=files") == 0
    rows = json.loads(capsys.readouterr().out)["actions"]
    assert any(a.get("will_remove") and a["dst"].endswith("/child") for a in rows)


def test_link_dry_run_does_not_initialize(home):
    root = setup(home)
    root.mkdir()
    (home / ".mackeep/audit.cfg").unlink()
    (home / ".mackeep").rmdir()
    config = home / ".mackeep.cfg"
    config.write_text(config.read_text().replace("audit\n", ""))
    assert run("--dry-run", "link") == 0
    assert not (home / ".mackeep").exists()


@pytest.mark.parametrize("args", [("link",), ("link", "install")])
def test_link_decline_reports_failure(home, args):
    root = setup(home)
    (home / "app").write_text("local")
    root.mkdir()
    (root / "app").write_text("backup")
    assert run("--force-no", *args, "audit") == 1
    assert (home / "app").read_text() == "local"


def test_sqlite_force_no_preserves_orphan_journal(home):
    root = setup(home)
    (home / ".mackeep/audit.cfg").write_text(
        "[application]\nname=Demo\n[sqlite_databases]\ndata.db\n"
    )
    db = sqlite3.connect(home / "data.db")
    db.execute("create table demo (id integer)")
    db.close()
    root.mkdir()
    (root / "data.db-wal").write_bytes(b"journal")
    assert run("--force-no", "backup", "audit") == 1
    assert (root / "data.db-wal").read_bytes() == b"journal"


def test_implicit_library_selection(home):
    (home / ".mackeep.cfg").write_text("[storage]\nengine = file_system\npath = storage\n")
    with (
        patch.object(
            library,
            "read_manifest",
            return_value={"files": {"other.cfg": "b" * 64}, "revision": "a" * 40},
        ),
        pytest.raises(ConfigError, match="selection"),
    ):
        library.remove("vim")


def test_shared_matcher_contract():
    from pathlib import Path

    from mackeep.excludes import Matcher

    for case in json.loads(Path(__file__).with_name("matcher_cases.json").read_text()):
        assert (
            Matcher(case["rules"]).is_excluded(case["path"], case["directory"]) == case["excluded"]
        )
