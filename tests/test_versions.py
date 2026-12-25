"""Full archive versions, project portability and deletion protection."""

import json
import os
import tarfile
from pathlib import Path
from unittest.mock import patch

import pytest

from mackeep.projects import ProjectStore
from tests.test_audit_regressions import definition, run, setup

VERSIONS = "[versions]\nenabled = true\nkeep = 2\n"


def test_local_archives_and_selected_restore(home, capsys):
    backup = setup(home, extra=VERSIONS)
    local = home / "app"
    for data in ("first", "second", "third", "fourth"):
        local.write_text(data)
        assert run("--force", "backup") == 0
    capsys.readouterr()
    assert run("--json", "versions", "list") == 0
    versions = json.loads(capsys.readouterr().out)["archives"]
    assert len(versions) == 2
    assert run("versions", "prepare", versions[-1]) == 0
    assert run("--dry-run", "restore", "--archive=" + versions[-1]) == 0
    assert local.read_text() == "fourth"
    assert run("--force", "restore", "--archive=" + versions[-1]) == 0
    assert local.read_text() == "second"
    assert (backup / "app").read_text() == "fourth"


def test_google_drive_uses_one_archive_and_local_copy(home, monkeypatch, capsys):
    root = setup(home, extra=VERSIONS)
    cfg = home / ".mackeep.cfg"
    cfg.write_text(cfg.read_text().replace("file_system", "google_drive"))
    monkeypatch.setattr(
        "mackeep.config.get_google_drive_folder_location", lambda: str(home / "storage")
    )
    (home / "app").write_text("version 1")
    assert run("--force", "backup") == 0
    assert not root.exists()
    archives = list((home / "storage").rglob("*.tar.gz"))
    assert len(archives) == 1
    capsys.readouterr()
    assert run("--json", "config") == 0
    result = json.loads(capsys.readouterr().out)
    current = Path(result["storage"]["resolved_backup_dir"])
    assert (current / "app").read_text() == "version 1"
    assert not current.is_relative_to(home / "storage")
    (current / "app").unlink()
    (home / "app").unlink()
    assert run("--force", "restore") == 0
    assert (home / "app").read_text() == "version 1"


def test_archive_failure_preserves_local_and_no_partial(home):
    root = setup(home, extra=VERSIONS)
    (home / "app").write_text("old")
    assert run("--force", "backup") == 0
    (home / "app").write_text("new")
    with patch("tarfile.open", side_effect=OSError("no space")):
        assert run("--force", "backup") == 1
    assert (root / "app").read_text() == "old"
    assert not list((home / "storage").rglob("*.tar.gz"))


def test_archive_rejects_invalid_members(home):
    setup(home, extra=VERSIONS)
    (home / "app").write_text("v1")
    for _ in range(2):
        assert run("--force", "backup") == 0
    archive = next((home / "storage").rglob("*.tar.gz"))
    with tarfile.open(archive, "w:gz") as writer:
        writer.addfile(tarfile.TarInfo("../outside"))
    assert run("versions", "prepare", archive.name) == 1
    assert not (home / "outside").exists()


def test_project_catalog_recovery(home):
    setup(home, extra="[projects]\nenabled=true\n")
    root = home / "source"
    root.mkdir()
    (root / "hello").write_text("example")
    store = ProjectStore(str(home / ".mackeep.cfg"))
    pid = store.update({"name": "Demo", "root": str(root), "files": ["hello"]})[0]["id"]
    store.update({"name": "Base", "projects": [pid], "exclude": ["*.bak"]}, template=True)
    assert run("--force", "backup") == 0
    store.path.unlink()
    target = home / "other"
    assert run("projects", "recover", "--project-data=" + json.dumps({pid: str(target)})) == 0
    assert store.load()[0]["exclude"] == ["*.bak"]
    assert run("--force", "projects", "restore", pid) == 0
    assert (target / "hello").read_text() == "example"
    assert run("projects", "recover") == 1


@pytest.mark.parametrize("named", [True, False])
def test_mass_removal_needs_exact_confirmation(home, capsys, named):
    root = setup(home)
    (home / "app").mkdir()
    for i in range(20):
        (home / f"app/{i}").touch()
    assert run("--force", "backup") == 0
    for i in range(15):
        (home / f"app/{i}").unlink()
    args = ["backup", "audit"] if named else ["backup"]
    capsys.readouterr()
    assert run("--json", "--force", *args) == 1
    assert (root / "app/0").exists()
    error = json.loads(capsys.readouterr().out)["error"]
    assert error["code"] == "mass_removal"
    assert (error["count"], error["total"]) == (15, 20)
    token = error["token"]
    (home / "app/15").unlink()
    assert run(*args, "--allow-removal=" + token) == 1
    capsys.readouterr()
    assert run("--json", *args) == 1
    token = json.loads(capsys.readouterr().out)["error"]["message"].split("--allow-removal=")[1]
    assert run(*args, "--allow-removal=" + token) == 0
    assert not (root / "app/0").exists()


def test_archive_requires_complete_gzip(home):
    setup(home, extra=VERSIONS)
    (home / "app").write_text("demo")
    for _ in range(2):
        assert run("--force", "backup") == 0
    archive = next((home / "storage").rglob("*.tar.gz"))
    archive.write_bytes(archive.read_bytes()[:-6])
    assert run("versions", "prepare", "latest") == 1


def test_cloud_backup_preserves_other_apps_on_fresh_machine(home, monkeypatch, capsys):
    setup(home, extra=VERSIONS)
    cfg = home / ".mackeep.cfg"
    cfg.write_text(
        cfg.read_text().replace("file_system", "google_drive").replace("audit", "audit\nother")
    )
    monkeypatch.setattr(
        "mackeep.config.get_google_drive_folder_location", lambda: str(home / "storage")
    )
    definition(home, "second", name="other")
    (home / "app").write_text("old")
    (home / "second").write_text("preserve")
    assert run("--force", "backup") == 0
    capsys.readouterr()
    assert run("--json", "config") == 0
    current = Path(json.loads(capsys.readouterr().out)["storage"]["resolved_backup_dir"])
    current.rename(home / "old-mac")
    (home / "second").unlink()
    (home / "app").write_text("new")
    assert run("--force", "backup", "audit") == 0
    assert (current / "second").read_text() == "preserve"
    assert (current / "app").read_text() == "new"


def test_parent_backup_does_not_replace_legacy_link_data(home):
    root = setup(home)
    (home / "app").mkdir()
    (root / "app").mkdir(parents=True)
    original = root / "app/source"
    original.write_text("live data")
    (home / "app/source").symlink_to(original)
    assert run("--force", "backup") == 1
    assert original.read_text() == "live data"


def test_archive_storage_is_not_a_backup_source(home):
    setup(home, files="storage/Mackeep.versions", extra=VERSIONS)
    (home / "storage/Mackeep.versions").mkdir(parents=True, exist_ok=True)
    assert run("--force", "backup") == 1


def test_named_backup_skips_unrelated_directories(home):
    root = setup(home)
    (home / "app").write_text("selected")
    assert run("--force", "backup") == 0
    other = root / "unrelated"
    other.mkdir()
    with patch("mackeep.removals.os.scandir", wraps=os.scandir) as scan:
        assert run("--force", "backup", "audit") == 0
    assert str(other) not in [call.args[0] for call in scan.call_args_list]


def test_cloud_project_restore_in_another_home(home, monkeypatch, capsys):
    setup(home, extra=VERSIONS + "[projects]\nenabled=true\n")
    config = home / ".mackeep.cfg"
    config.write_text(config.read_text().replace("file_system", "google_drive"))
    monkeypatch.setattr(
        "mackeep.config.get_google_drive_folder_location", lambda: str(home / "storage")
    )
    source = home / "src"
    source.mkdir()
    (source / "content").write_text("project")
    (home / "app").write_text("application")
    pid = ProjectStore(str(config)).update(
        {"name": "Example", "root": str(source), "files": ["."]}
    )[0]["id"]
    assert run("--force", "backup") == 0
    new = home / "another-home"
    new.mkdir()
    monkeypatch.setenv("HOME", str(new))
    monkeypatch.setenv("XDG_CONFIG_HOME", str(new / ".config"))
    setup(new)
    (new / ".mackeep.cfg").write_text(config.read_text())
    capsys.readouterr()
    assert run("--json", "config") == 0
    archive = "--archive=" + json.loads(capsys.readouterr().out)["archives"][0]
    assert run("--json", "projects", "recover", archive) == 0
    assert json.loads(capsys.readouterr().out)["projects"][0]["id"] == pid
    mapping = "--project-data=" + json.dumps({pid: str(new / "new-root")})
    assert run("--json", "projects", "recover", archive, mapping) == 0
    assert run("--json", "restore", "--dry-run", archive) == 0
    assert not (new / "app").exists()
    assert run("--json", "restore", "--force", archive) == 0
    assert (new / "new-root/content").read_text() == "project"
    assert (new / "app").read_text() == "application"
