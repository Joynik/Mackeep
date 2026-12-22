"""Project persistence and independent root-relative backup behavior."""

import uuid
from pathlib import Path

import pytest

from mackeep.config import ConfigError
from mackeep.mackeep import Mackeep
from mackeep.projects import ProjectProfile, ProjectStore, validate


@pytest.fixture
def project(home, tmp_path_factory):
    """Create a project outside HOME and an isolated storage configuration."""
    root = tmp_path_factory.mktemp("project")
    (home / ".mackeep.cfg").write_text(
        f"[storage]\nengine = file_system\npath = {home / 'storage'}\ndirectory = Mackeep\n",
    )
    return validate(
        {"id": str(uuid.uuid4()), "name": "Example", "root": str(root), "files": ["src"]}
    )


def test_project_backup_restore_preserves_exclusions(home, project):
    """Restore outside HOME and retain excluded local files."""
    root = Path(project["root"])
    (root / "src").mkdir()
    (root / "src/code").write_text("original")
    (root / "src/cache").write_text("secret")
    project["exclude"] = ["cache"]
    profile = ProjectProfile(Mackeep(), project, False, False)
    profile.copy_files_to_mackeep_folder()
    backup = home / "storage/Mackeep/Project" / project["name"] / "src"
    assert (backup / "code").read_text() == "original"
    assert not (backup / "cache").exists()
    (root / "src/code").write_text("changed")
    profile.copy_files_from_mackeep_folder()
    assert (root / "src/code").read_text() == "original"
    assert (root / "src/cache").read_text() == "secret"


def test_store_rename_and_delete_retain_identity(home, project):
    """Definitions remain independent from application definitions."""
    store = ProjectStore(str(home / ".mackeep.cfg"))
    store.update(project)
    project["name"] = "Renamed"
    store.update(project)
    assert store.load() == [project]
    duplicate = {**project, "id": str(uuid.uuid4())}
    with pytest.raises(ConfigError, match="unique"):
        store.update(duplicate)
    assert store.load() == [project]
    store.update(None, project["id"])
    assert store.load() == []


@pytest.mark.parametrize("entry", ["../outside", "/absolute", "src/../../outside"])
def test_reject_escaping_entries(project, entry):
    """Relative paths cannot escape the selected project root."""
    with pytest.raises(ConfigError, match="relative"):
        validate({**project, "files": [entry]})


def test_dry_run_creates_nothing(home, project):
    """Planning must not initialize storage or project state."""
    root = Path(project["root"])
    (root / "src").write_text("data")
    profile = ProjectProfile(Mackeep(read_only=True), project, True, False)
    profile.copy_files_to_mackeep_folder()
    assert not (home / "storage/Mackeep").exists()


def cli(monkeypatch, capsys, *arguments):
    """Run real CLI parsing and decode every JSON document or event."""
    import json

    from mackeep_cli.main import main

    monkeypatch.setattr("sys.argv", ["mackeep-cli", "--json", *arguments])
    code = 0
    try:
        main()
    except SystemExit as exc:
        code = exc.code
    captured = capsys.readouterr()
    return code, [json.loads(line) for line in captured.out.splitlines()]


def test_cli_crud_and_global_toggle(home, project, monkeypatch, capsys):
    """Global backups include enabled projects without exposing them as applications."""
    import json

    config = home / ".mackeep.cfg"
    config.write_text(
        config.read_text() + "\n[applications_to_sync]\n\n[projects]\nenabled = true\n"
    )
    (home / "storage/Mackeep").mkdir()
    root = Path(project["root"])
    (root / "src").write_text("original")
    code, _ = cli(monkeypatch, capsys, "projects", "save", "--project-data=" + json.dumps(project))
    assert code == 0
    code, listed = cli(monkeypatch, capsys, "projects", "list")
    assert code == 0
    assert listed == [[project]]
    code, events = cli(monkeypatch, capsys, "backup")
    assert code == 0
    assert events[-1]["event"] == "done"
    backup = home / "storage/Mackeep/Project" / project["name"] / "src"
    assert backup.read_text() == "original"
    config.write_text(config.read_text().replace("enabled = true", "enabled = false"))
    (root / "src").write_text("new")
    code, _ = cli(monkeypatch, capsys, "backup")
    assert code == 0
    assert backup.read_text() == "original"
    assert ProjectStore(str(config)).load() == [project]
    code, _ = cli(monkeypatch, capsys, "projects", "backup")
    assert code != 0
    config.write_text(config.read_text().replace("enabled = false", "enabled = true"))
    code, _ = cli(monkeypatch, capsys, "--force", "projects", "restore", project["id"])
    assert code == 0
    assert (root / "src").read_text() == "original"
    code, _ = cli(monkeypatch, capsys, "projects", "delete", project["id"])
    assert code == 0
    assert backup.read_text() == "original"


def test_project_symlink_escape_rejected(home, project):
    """A selected path cannot follow a directory link outside the project."""
    root = Path(project["root"])
    (root / "src").symlink_to(home, target_is_directory=True)
    profile = ProjectProfile(Mackeep(), project, False, False)
    with pytest.raises(ConfigError, match="escapes"):
        profile.copy_files_to_mackeep_folder()
    assert not (home / "storage/Mackeep").exists()


def test_project_failure_retains_previous_snapshot(home, project, monkeypatch):
    """A failed copy preserves both the old snapshot and the local source."""
    from mackeep import utils

    root = Path(project["root"])
    (root / "src").write_text("original")
    profile = ProjectProfile(Mackeep(), project, False, False)
    profile.copy_files_to_mackeep_folder()
    (root / "src").write_text("new")

    def fail(*_args, **_kwargs):
        raise OSError("injected failure")

    monkeypatch.setattr(utils, "copy", fail)
    profile.copy_files_to_mackeep_folder()
    assert profile.failed
    backup = home / "storage/Mackeep/Project" / project["name"] / "src"
    assert backup.read_text() == "original"
    assert (root / "src").read_text() == "new"


def test_full_project_restore_keeps_local_excluded_directory(project):
    """The dot entry selects the whole project without losing excluded data."""
    root = Path(project["root"])
    (root / "code").write_text("original")
    (root / ".cache").mkdir()
    (root / ".cache/local").write_text("keep")
    project.update(files=["."], exclude=[".cache/"])
    profile = ProjectProfile(Mackeep(), project, False, False)
    profile.copy_files_to_mackeep_folder()
    (root / "code").write_text("changed")
    profile.copy_files_from_mackeep_folder()
    assert (root / "code").read_text() == "original"
    assert (root / ".cache/local").read_text() == "keep"


def test_removed_project_entry_cleans_only_owned_backup(home, project):
    """Project cleanup cannot delete another project's snapshot."""
    root = Path(project["root"])
    (root / "src").write_text("data")
    profile = ProjectProfile(Mackeep(), project, False, False)
    profile.copy_files_to_mackeep_folder()
    other = {**project, "id": str(uuid.uuid4()), "name": "Other"}
    ProjectProfile(Mackeep(), other, False, False).copy_files_to_mackeep_folder()
    project["files"] = []
    ProjectProfile(Mackeep(), project, False, False).copy_files_to_mackeep_folder()
    base = home / "storage/Mackeep/Project"
    assert not (base / project["name"] / "src").exists()
    assert (base / other["name"] / "src").read_text() == "data"


def test_nested_symlink_is_copied_without_traversal(home, project):
    """Nested directory symlinks remain links instead of copying external files."""
    root = Path(project["root"])
    (root / "src").mkdir()
    (root / "src/link").symlink_to(home, target_is_directory=True)
    ProjectProfile(Mackeep(), project, False, False).copy_files_to_mackeep_folder()
    link = home / "storage/Mackeep/Project" / project["name"] / "src/link"
    assert link.is_symlink()
    assert link.readlink() == home


def test_project_restore_to_missing_source_root(project):
    """Restoring can recreate the configured root after it has been removed."""
    import shutil

    root = Path(project["root"])
    (root / "src").write_text("original")
    profile = ProjectProfile(Mackeep(), project, False, False)
    profile.copy_files_to_mackeep_folder()
    shutil.rmtree(root)
    profile.copy_files_from_mackeep_folder()
    assert (root / "src").read_text() == "original"


def test_application_external_path_policy_is_unchanged(project):
    """Project roots outside HOME do not enable external application paths."""
    from mackeep.application import ApplicationProfile

    config = Mackeep()
    assert not config.config.allow_external_paths
    profile = ApplicationProfile(config, {project["root"] + "/src"}, False, False)
    with pytest.raises(ConfigError, match="External paths are disabled"):
        profile.preflight("copy_files_to_mackeep_folder")


def test_project_commit_failure_rolls_back(home, project, monkeypatch):
    """Failure during commit restores all earlier project replacements."""
    import os

    root = Path(project["root"])
    (root / "src").write_text("old")
    profile = ProjectProfile(Mackeep(), project, False, False)
    profile.copy_files_to_mackeep_folder()
    (root / "src").write_text("new")
    (root / "extra").write_text("new entry")
    project["files"].append("extra")
    profile = ProjectProfile(Mackeep(), project, False, False)
    replace = os.replace

    def fail_state(source, destination):
        if str(destination).endswith("owners.json") and str(source).endswith("/new"):
            raise OSError("injected state commit failure")
        return replace(source, destination)

    monkeypatch.setattr(os, "replace", fail_state)
    profile.copy_files_to_mackeep_folder()
    assert profile.failed
    backup = home / "storage/Mackeep/Project" / project["name"]
    assert (backup / "src").read_text() == "old"
    assert not (backup / "extra").exists()


def test_corrupt_store_does_not_overwrite_definitions(home, project):
    """Malformed persistent definitions fail visibly instead of silently resetting."""
    store = ProjectStore(str(home / ".mackeep.cfg"))
    store.path.write_text('[{"name": "missing id"}]')
    with pytest.raises(ConfigError, match="persistent identifiers"):
        store.update(project)
    assert store.path.read_text() == '[{"name": "missing id"}]'


def test_legacy_link_selection_never_includes_projects(home, project):
    """The new feature cannot route project data through legacy link operations."""
    from mackeep.appsdb import ApplicationsDatabase
    from mackeep_cli.main import _Context, _resolve_apps

    config = home / ".mackeep.cfg"
    config.write_text(
        config.read_text() + "\n[applications_to_sync]\n\n[projects]\nenabled = true\n"
    )
    ProjectStore(str(config)).update(project)
    context = _Context(str(config), Mackeep(), ApplicationsDatabase(), False, False)
    assert _resolve_apps(None, context) == set()
    assert _resolve_apps(None, context, include_projects=True) == {"project:" + project["id"]}


def test_application_cannot_overwrite_project_namespace(home, project, monkeypatch, capsys):
    """Protect retained project snapshots even when the feature is disabled."""
    config = home / ".mackeep.cfg"
    config.write_text(config.read_text() + "\n[applications_to_sync]\ncollision\n")
    custom = home / ".mackeep"
    custom.mkdir()
    (custom / "collision.cfg").write_text(
        "[application]\nname = Collision\n[configuration_files]\nProject\n"
    )
    (home / "Project").mkdir()
    (home / "Project/file").write_text("application")
    ProjectStore(str(config)).update(project)
    (home / "storage/Mackeep").mkdir()
    code, _ = cli(monkeypatch, capsys, "backup")
    assert code != 0
    assert not (home / "storage/Mackeep/Project").exists()


def test_unchecked_project_is_excluded_from_global_backup(home, project, monkeypatch, capsys):
    """Per-project selection is independent from the application selection."""
    config = home / ".mackeep.cfg"
    config.write_text(
        config.read_text() + "\n[applications_to_sync]\n\n[projects]\nenabled = true\n"
    )
    (home / "storage/Mackeep").mkdir()
    (Path(project["root"]) / "src").write_text("data")
    project["enabled"] = False
    ProjectStore(str(config)).update(project)
    code, _ = cli(monkeypatch, capsys, "backup")
    assert code == 0
    assert not (home / "storage/Mackeep/Project").exists()
    code, _ = cli(monkeypatch, capsys, "projects", "backup", project["id"])
    assert code == 0
    assert (home / "storage/Mackeep/Project" / project["name"] / "src").read_text() == "data"


def test_project_namespace_symlink_cannot_redirect_backup(home, project):
    """A storage symlink cannot redirect a project into another snapshot."""
    root = Path(project["root"])
    (root / "src").write_text("source")
    base = home / "storage/Mackeep/Project"
    base.mkdir(parents=True)
    other = base / "other"
    other.mkdir()
    (other / "src").write_text("keep")
    (base / project["name"]).symlink_to(other, target_is_directory=True)
    with pytest.raises(ConfigError, match="symbolic link"):
        ProjectProfile(Mackeep(), project, False, False).copy_files_to_mackeep_folder()
    assert (other / "src").read_text() == "keep"


@pytest.mark.parametrize("name", [".", "..", "../outside", "nested/name", "nested\\name"])
def test_project_name_must_be_one_folder(project, name):
    """Names cannot escape the project backup namespace."""
    with pytest.raises(ConfigError, match="folder names"):
        validate({**project, "name": name})


def test_project_rename_uses_new_folder(home, project):
    """The next backup follows a renamed project and retains its ownership identity."""
    (Path(project["root"]) / "src").write_text("data")
    ProjectProfile(Mackeep(), project, False, False).copy_files_to_mackeep_folder()
    project["name"] = "Renamed"
    ProjectProfile(Mackeep(), project, False, False).copy_files_to_mackeep_folder()
    assert (home / "storage/Mackeep/Project/Renamed/src").read_text() == "data"


@pytest.mark.parametrize("action", ["backup", "restore"])
@pytest.mark.parametrize("global_run", [True, False])
def test_reused_project_name(home, project, tmp_path, monkeypatch, capsys, action, global_run):
    """A new UUID must never reuse a retained snapshot in either direction."""
    config = home / ".mackeep.cfg"
    config.write_text(
        config.read_text() + "\n[applications_to_sync]\n\n[projects]\nenabled = true\n"
    )
    store = ProjectStore(str(config))
    store.update(project)
    (Path(project["root"]) / "src").write_text("original")
    ProjectProfile(Mackeep(), project, False, False).copy_files_to_mackeep_folder()
    capsys.readouterr()
    store.update(None, project["id"])
    root = tmp_path / "new"
    root.mkdir()
    (root / "src").write_text("new")
    replacement = {**project, "id": str(uuid.uuid4()), "root": str(root)}
    store.update(replacement)
    args = [action] if global_run else ["projects", action, replacement["id"]]
    for flag in ("--dry-run", "--force"):
        code, events = cli(monkeypatch, capsys, flag, *args)
        assert code != 0
        assert "another project" in str(events)
    assert (root / "src").read_text() == "new"
    assert (home / "storage/Mackeep/Project/Example/src").read_text() == "original"


def test_equivalent_project_names(home, project):
    """Reject Unicode aliases both on save and when reading an edited file."""
    import json

    store = ProjectStore(str(home / ".mackeep.cfg"))
    first = {**project, "name": "Café"}
    second = {**project, "name": "CAFE\u0301", "id": str(uuid.uuid4())}
    store.update(first)
    with pytest.raises(ConfigError, match="unique"):
        store.update(second)
    assert store.load() == [first]
    store.path.write_text(json.dumps([first, second]))
    with pytest.raises(ConfigError, match="unique"):
        store.load()


def test_unindexed_project_snapshot(home, project):
    """Do not adopt an existing snapshot when its ownership cannot be checked."""
    folder = home / "storage/Mackeep/Project/Example"
    folder.mkdir(parents=True)
    (folder / "src").write_text("retained")
    local = Path(project["root"]) / "src"
    local.write_text("local")
    profile = ProjectProfile(Mackeep(), project, False, False)
    with pytest.raises(ConfigError, match="ownership"):
        profile.copy_files_from_mackeep_folder()
    with pytest.raises(ConfigError, match="ownership"):
        profile.copy_files_to_mackeep_folder()
    assert (folder / "src").read_text() == "retained"
    assert local.read_text() == "local"


def test_legacy_project_file_migrates_only_on_save(home, project, monkeypatch, capsys):
    import json

    store = ProjectStore(str(home / ".mackeep.cfg"))
    new = home / ".mackeep-project.json"
    old = home / ".mackeep.cfg.projects.json"
    assert store.path == new
    original = json.dumps([project])
    old.write_text(original)
    assert store.load() == [project]
    assert cli(monkeypatch, capsys, "config")[1][0]["projects_file"] == str(old)
    assert not new.exists()
    renamed = {**project, "name": "Updated"}
    store.update(renamed)
    assert not old.exists()
    assert store.path == new
    assert store.load() == [renamed]
    assert (home / ".mackeep-project.json.bak").read_text() == original
    assert cli(monkeypatch, capsys, "config")[1][0]["projects_file"] == str(new)


def test_project_file_conflict_preserves_both_files(home, project):
    store = ProjectStore(str(home / ".mackeep.cfg"))
    store.update(project)
    original = store.path.read_bytes()
    legacy = home / ".mackeep.cfg.projects.json"
    legacy.write_text("[]")
    with pytest.raises(ConfigError, match="Both project files"):
        store.update(None, project["id"])
    assert store.path.read_bytes() == original
    assert legacy.read_text() == "[]"


def test_custom_config_project_files_do_not_collide(home, project):
    store = ProjectStore(str(home / "personal.cfg"))
    store.update(project)
    assert store.path == home / "personal.cfg.projects.json"
    assert ProjectStore(str(home / ".mackeep.cfg")).load() == []


def test_project_migration_failure_keeps_legacy_file(home, project):
    import json

    store = ProjectStore(str(home / ".mackeep.cfg"))
    old = home / ".mackeep.cfg.projects.json"
    old.write_text(json.dumps([project]))
    (home / ".mackeep-project.json.bak").mkdir()
    with pytest.raises(IsADirectoryError):
        store.update(None, project["id"])
    assert not (home / ".mackeep-project.json").exists()
    assert store.load() == [project]


def test_xdg_project_file_is_distinct(home):
    assert ProjectStore(str(home / "mackeep.cfg")).path == home / "mackeep-project.json"


def test_template_cli_roundtrip(home, project, monkeypatch, capsys):
    """The same links drive previews, backup and restore without flattening project data."""
    import json

    config = home / ".mackeep.cfg"
    config.write_text(config.read_text() + "\n[projects]\nenabled = true\n")
    (home / "storage/Mackeep").mkdir()
    root = Path(project["root"])
    (root / "shared").mkdir()
    (root / "shared/code").write_text("before")
    (root / "shared/cache").write_text("private")
    project["files"] = []

    def run(*args):
        code, result = cli(monkeypatch, capsys, "projects", *args)
        assert code == 0, result
        return result[-1]

    run("save", "--project-data=" + json.dumps(project))
    rule = {"name": "Base", "files": ["shared"], "projects": [project["id"]]}
    catalog = run("templates", "save", "--project-data=" + json.dumps(rule))
    first = catalog["templates"][0]
    second = {"name": "Language", "exclude": ["cache"], "files": ["shared"]}
    catalog = run("templates", "save", "--project-data=" + json.dumps(second))
    edited = run("list")[0]
    edited["templates"].append(catalog["templates"][1]["id"])
    run("save", "--project-data=" + json.dumps(edited))
    item = run("list", "--catalog")["projects"][0]
    assert item["files"] == []
    assert item["effectiveFiles"] == ["shared"]
    assert item["effectiveExclude"] == ["cache"]
    run("backup")
    backup = home / "storage/Mackeep/Project/Example/shared"
    assert (backup / "code").read_text() == "before"
    assert not (backup / "cache").exists()
    (root / "shared/code").write_text("after")
    run("--force", "restore", project["id"])
    assert (root / "shared/code").read_text() == "before"
    run("templates", "delete", first["id"], "--drop")
    assert run("list")[0]["files"] == []
    assert (backup / "code").exists()


@pytest.mark.parametrize("transfer", [True, False])
def test_template_lifecycle(home, project, transfer):
    """Update all links, suspend globally, then transfer or drop only inherited rules."""
    store = ProjectStore(str(home / ".mackeep.cfg"))
    store.update(project)
    other = {**project, "name": "Other", "id": str(uuid.uuid4())}
    store.update(other)
    rule = {
        "name": "Base",
        "id": str(uuid.uuid4()),
        "files": ["src", ".env"],
        "exclude": ["cache"],
        "projects": [project["id"], other["id"]],
    }
    store.update(rule, template=True)
    assert all(item["files"] == ["src", ".env"] for item in store.load())
    store.update({**rule, "enabled": False}, template=True)
    assert all(item["files"] == ["src"] and not item["exclude"] for item in store.load())
    store.update({**rule, "files": ["updated"], "name": "Renamed"}, template=True)
    assert all(item["files"] == ["src", "updated"] for item in store.load())
    store.update(None, rule["id"], template=True, transfer=transfer)
    for item in store.load():
        assert "templates" not in item
        assert item["files"] == (["src", "updated"] if transfer else ["src"])
        assert item["exclude"] == (["cache"] if transfer else [])


def test_invalid_template_edits_are_atomic(home, project):
    """Invalid links and escaping paths must not modify the file."""
    store = ProjectStore(str(home / ".mackeep.cfg"))
    store.update(project)
    before = store.path.read_bytes()
    for value in ({"files": ["../outside"]}, {"projects": ["unknown"]}):
        with pytest.raises(ConfigError):
            store.update({"name": "Base", **value}, template=True)
    with pytest.raises(ConfigError):
        store.update({**project, "templates": ["missing"]})
    assert store.path.read_bytes() == before


def test_template_aliases_and_ordered_exclusions(home, project):
    """A repeated exclusion after a negation still wins when template rules are merged."""
    store = ProjectStore(str(home / ".mackeep.cfg"))
    store.update({**project, "exclude": ["cache", "!cache"]})
    rule = {"name": "Base", "files": ["./src/"], "exclude": ["cache"], "projects": [project["id"]]}
    store.update(rule, template=True)
    result = store.load()[0]
    assert result["files"] == ["src"]
    assert ProjectProfile(Mackeep(), result, True, False).is_excluded("cache")
