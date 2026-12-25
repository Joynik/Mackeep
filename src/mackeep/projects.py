"""Independent project definitions and root-relative transactional profiles."""

import json
import os
import shutil
import tempfile
import uuid
from pathlib import Path
from typing import Any

from .application import ApplicationProfile
from .backupstate import BackupState
from .config import ConfigError, project_paths
from .excludes import Matcher
from .jsonapi import SCHEMA_VERSION
from .locking import storage_lock
from .mackeep import Mackeep
from .paths import folded_path, inside, validate_pair

PREFIX = "project:"


class ProjectStore:
    """Keep definitions beside the selected config, outside the application catalog."""

    def __init__(self, config_path: str) -> None:
        self.paths = project_paths(config_path)

    @property
    def path(self) -> Path:
        """Resolve on each access so a migration is visible to existing readers."""
        return next((path for path in self.paths if os.path.lexists(path)), self.paths[0])

    def load(self) -> list[dict[str, Any]]:
        """Resolve active template rules for every operation."""
        projects, templates = self.records()
        return [_resolve(project, templates) for project in projects]

    def definitions(self) -> list[dict[str, Any]]:
        """Return only editable project data for list/save round trips."""
        return self.records()[0]

    def catalog(self) -> dict[str, Any]:
        """Keep editable paths separate from the effective rules."""
        projects, templates = self.records()
        for project in projects:
            if not project.get("templates"):
                continue
            resolved = _resolve(project, templates)
            project["effectiveFiles"] = resolved["files"]
            project["effectiveExclude"] = resolved["exclude"]
        return {"schema_version": SCHEMA_VERSION, "projects": projects, "templates": templates}

    def records(self) -> tuple[list[dict[str, Any]], list[dict[str, Any]]]:
        """Read all definitions without creating files."""
        path = self.path
        if len(self.paths) > 1 and all(os.path.lexists(candidate) for candidate in self.paths):
            raise ConfigError(f"Both project files exist: {self.paths[0]} and {self.paths[1]}")
        if not path.exists():
            return [], []
        try:
            values = json.loads(path.read_text())
            templates = []
            if isinstance(values, dict):
                raw = values["templates"]
                if not isinstance(raw, list) or any(
                    not isinstance(t, dict) or not t.get("id") for t in raw
                ):
                    raise ValueError("Invalid stored templates")
                templates = [_template(t) for t in raw]
                _unique(templates)
                values = values["projects"]
            if not isinstance(values, list):
                raise ValueError("Expected a project list")
            if any(not isinstance(value, dict) or not value.get("id") for value in values):
                raise ValueError("Stored projects require persistent identifiers")
            projects = [validate(value) for value in values]
            ids = [value["id"] for value in projects]
            names = [folded_path(value["name"]) for value in projects]
            if len(set(ids)) != len(ids) or len(set(names)) != len(names):
                raise ValueError("Project identifiers and names must be unique")
        except (ValueError, TypeError, KeyError) as exc:
            raise ConfigError(f"Invalid project definitions: {exc}") from exc
        _check_links(projects, templates)
        return projects, templates

    def recover(self, source: Path, roots: dict[str, str] | None) -> dict[str, Any]:
        """Read portable definitions or import them with explicit root mappings."""
        if source.is_symlink() or source.parent.is_symlink() or not source.is_file():
            raise ConfigError("No portable project catalog in this snapshot")
        reader = ProjectStore(str(source))
        reader.paths = (source,)
        projects, templates = reader.records()
        if roots is None:
            return reader.catalog()
        with storage_lock(str(self.paths[-1])):
            if any(os.path.lexists(path) for path in self.paths):
                raise ConfigError(
                    "Project settings already exist. Recovery will not overwrite them."
                )
            if not isinstance(roots, dict) or set(roots) != {p["id"] for p in projects}:
                raise ConfigError("Choose a destination root for every project")
            mapped = [validate({**p, "root": roots[p["id"]]}) for p in projects]
            for project in mapped:
                validate_pair(project["root"], str(source.parent.parent))
            self._write(self.paths[0], self.paths[0], {"projects": mapped, "templates": templates})
        return self.catalog()

    def update(
        self,
        value: dict[str, Any] | None,
        identifier: str = "",
        *,
        template: bool = False,
        transfer: bool = False,
    ) -> list[dict[str, Any]]:
        """Atomically save or delete one definition, retaining existing backups."""
        target = self.paths[0]
        # Use the original lock identity to serialize edits with older CLI versions.
        with storage_lock(str(self.paths[-1])):
            source = self.path
            if source.is_symlink():
                raise ConfigError("The project settings file cannot be a symlink")
            projects, templates = self.records()
            if template:
                _edit_template(projects, templates, value, identifier, transfer)
            elif value is None:
                if not any(project["id"] == identifier for project in projects):
                    raise ConfigError(f"Unknown project: {identifier}")
                projects = [project for project in projects if project["id"] != identifier]
            else:
                project = validate(value)
                for old in projects:
                    if old["id"] == project["id"] and "precedence" in old:
                        project["precedence"] = old["precedence"]
                projects = [old for old in projects if old["id"] != project["id"]]
                projects.append(project)
                _unique(projects)
            _check_links(projects, templates)
            document = {"projects": projects, "templates": templates} if templates else projects
            self._write(source, target, document)
        return projects

    @staticmethod
    def _write(source: Path, target: Path, document: Any) -> None:
        target.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        descriptor, temporary = tempfile.mkstemp(prefix=".mackeep-projects-", dir=target.parent)
        try:
            with os.fdopen(descriptor, "w", encoding="utf-8") as stream:
                stream.write(json.dumps(document, indent=2) + "\n")
                stream.flush()
                os.fsync(stream.fileno())
            backup = target.with_name(target.name + ".bak")
            if backup.is_symlink():
                raise ConfigError("The project settings backup cannot be a symlink")
            if source != target:
                # Publish without overwriting a concurrently created destination.
                # If interrupted, both files survive and load() reports the conflict.
                os.link(temporary, target)
                try:
                    os.replace(source, backup)
                except OSError:
                    if target.samefile(temporary):
                        target.unlink()
                    raise
            else:
                if source.exists():
                    shutil.copy2(source, backup)
                os.replace(temporary, target)
        finally:
            Path(temporary).unlink(missing_ok=True)


def validate(value: Any) -> dict[str, Any]:
    """Validate definition data without imposing application HOME/XDG restrictions."""
    if not isinstance(value, dict):
        raise ConfigError("Expected a project object")
    identifier = value.get("id") or str(uuid.uuid4())
    try:
        identifier = str(uuid.UUID(identifier))
    except (ValueError, TypeError, AttributeError) as exc:
        raise ConfigError("Invalid project identifier") from exc
    name = value.get("name", "")
    root = value.get("root", "")
    if not isinstance(name, str) or not name.strip() or any(c in name for c in "\n\r\0"):
        raise ConfigError("A project name is required")
    if name.strip() in {".", ".."} or any(c in name for c in "/\\"):
        raise ConfigError("Project names must be valid folder names")
    if not isinstance(root, str) or not os.path.isabs(root) or "\0" in root:
        raise ConfigError("The project root must be an absolute path")
    files = value.get("files", [])
    exclude = value.get("exclude", [])
    if not isinstance(files, list) or not isinstance(exclude, list):
        raise ConfigError("Project paths and exclusions must be lists")
    for entry in files:
        if (
            not isinstance(entry, str)
            or not entry.strip()
            or os.path.isabs(entry)
            or ".." in Path(entry).parts
            or "\0" in entry
        ):
            raise ConfigError("Project paths must be relative to the project root")
    if any(not isinstance(pattern, str) or "\0" in pattern for pattern in exclude):
        raise ConfigError("Invalid project exclusion")
    enabled = value.get("enabled", True)
    if not isinstance(enabled, bool):
        raise ConfigError("Project enabled must be true or false")
    links = _ids(value.get("templates", []))
    precedence = value.get("precedence", {})
    if not isinstance(precedence, dict):
        raise ConfigError("Invalid transferred exclusion order")
    precedence = {key: _ids(ids) for key, ids in precedence.items() if key in exclude}
    return {
        **({"templates": links} if links else {}),
        **({"precedence": precedence} if precedence else {}),
        "schema_version": SCHEMA_VERSION,
        "id": identifier,
        "name": name.strip(),
        "root": os.path.normpath(root),
        "files": list(dict.fromkeys(files)),
        "exclude": exclude,
        "enabled": enabled,
    }


type Record = dict[str, Any]


def _ids(values: Any) -> list[str]:
    if not isinstance(values, list) or not all(isinstance(item, str) for item in values):
        raise ConfigError("Expected a list of identifiers")
    return list(dict.fromkeys(values))


def _unique(items: list[Record]) -> None:
    if len({item["id"] for item in items}) != len(items) or len(
        {folded_path(item["name"]) for item in items}
    ) != len(items):
        raise ConfigError("Names and identifiers must be unique")


def _template(value: Record) -> Record:
    if not isinstance(value, dict) or "templates" in value:
        raise ConfigError("Expected a template object without nested templates")
    rule = validate({**value, "root": "/"})
    del rule["root"]
    return rule


def _check_links(projects: list[Record], templates: list[Record]) -> None:
    known = {item["id"] for item in templates}
    for project in projects:
        if not known.issuperset(project.get("templates", [])):
            raise ConfigError("Unknown project template")


def _merge(project: Record, rules: list[Record]) -> Record:
    result = project.copy()
    paths: dict[str, str] = {}
    patterns = []
    for item in [project, *rules]:
        for path in item["files"]:
            paths.setdefault(os.path.normpath(path), path)
        patterns.extend(item["exclude"])
    result["files"] = list(paths.values())
    # Last match wins, including re-exclusions after a negated pattern.
    result["exclude"] = list(reversed(dict.fromkeys(reversed(patterns))))
    return result


def _resolve(project: Record, templates: list[Record]) -> Record:
    links = set(project.get("templates", []))
    rules = [t for t in templates if t["enabled"] and t["id"] in links]
    result = _merge(project, rules) if links else project.copy()
    order = project.get("precedence", {})
    if order:
        # A transferred rule keeps its slot relative to still-linked templates.
        pending = list(project["exclude"])
        patterns = []
        for rule in rules:
            patterns.extend(p for p in pending if rule["id"] not in order.get(p, []))
            pending = [p for p in pending if rule["id"] in order.get(p, [])]
            patterns.extend(rule["exclude"])
        result["exclude"] = list(reversed(dict.fromkeys(reversed(patterns + pending))))
    return result


def _edit_template(
    projects: list[Record],
    templates: list[Record],
    value: Record | None,
    identifier: str,
    transfer: bool,
) -> None:
    if value is not None:
        rule = _template(value)
        identifier = rule["id"]
        # Editing or toggling a template must not change pattern precedence.
        for index, existing in enumerate(templates):
            if existing["id"] == identifier:
                templates[index] = rule
                break
        else:
            templates.append(rule)
        _unique(templates)
        if "projects" not in value:
            return
        members = set(_ids(value["projects"]))
        if members.difference(project["id"] for project in projects):
            raise ConfigError("Unknown template project")
    else:
        rule = next((t for t in templates if t["id"] == identifier), None)
        if rule is None:
            raise ConfigError("Unknown template")
        preceding = [t["id"] for t in templates[: templates.index(rule)]]
        templates.remove(rule)
        members = set()
    for project in projects:
        links = project.get("templates", [])
        if project["id"] in members:
            if identifier not in links:
                project["templates"] = [*links, identifier]
        elif identifier in links:
            if value is None and transfer:
                if project.get("precedence"):
                    project["exclude"] = _resolve(project, [rule])["exclude"]
                project.update(
                    _merge(
                        project,
                        [{**rule, "exclude": [] if project.get("precedence") else rule["exclude"]}],
                    )
                )
                if preceding and rule["exclude"]:
                    order = project.setdefault("precedence", {})
                    for pattern in rule["exclude"]:
                        order[pattern] = preceding
            links.remove(identifier)
            if not links:
                del project["templates"]


class ProjectProfile(ApplicationProfile):
    """Reuse the copy engine while mapping paths from a project's own root."""

    def __init__(
        self, mackeep: Mackeep, project: dict[str, Any], dry_run: bool, verbose: bool
    ) -> None:
        super().__init__(mackeep, set(project["files"]), dry_run, verbose)
        self.project = project
        self.configure(exclude=Matcher(project["exclude"]), app_name=PREFIX + project["id"])

    def get_filepaths(self, filename: str) -> tuple[str, str]:
        """Map a project-relative path into its isolated backup namespace."""
        return (
            os.path.normpath(os.path.join(self.project["root"], filename)),
            os.path.normpath(
                os.path.join(
                    self.mackeep.mackeep_folder,
                    "Project",
                    self.project["name"],
                    filename,
                )
            ),
        )

    def preflight(self, action: str) -> None:
        """Reject overlapping roots and escaping parents before any writes."""
        root = self.project["root"]
        storage = self.mackeep.mackeep_folder
        validate_pair(root, storage)
        namespace = os.path.join(storage, "Project", self.project["name"])
        expected = os.path.join(os.path.realpath(storage), "Project", self.project["name"])
        if os.path.realpath(namespace) != expected:
            raise ConfigError(f"Project backup namespace contains a symbolic link: {namespace}")
        if os.path.isdir(namespace):
            key = folded_path(self.project["name"])
            owners = {
                owner
                for owner, paths in (self.restore_state or BackupState(storage)).owners.items()
                if owner.startswith(PREFIX)
                and any(
                    path.startswith("Project/") and folded_path(path.split("/", 2)[1]) == key
                    for path in paths
                )
            }
            if owners - {self.app_name}:
                raise ConfigError(
                    f"Backup belongs to another project: {namespace}. Choose a different project name."
                )
            if not owners and os.listdir(namespace):
                raise ConfigError(f"Cannot verify project backup ownership: {namespace}")
        for filename in self.files:
            local, backup = self.get_filepaths(filename)
            for path, boundary in ((local, root), (backup, storage)):
                if not inside(os.path.realpath(path), os.path.realpath(boundary)):
                    raise ConfigError(f"Project path escapes its root: {path}")
            if action == "copy_files_to_mackeep_folder" and not os.path.isdir(root):
                raise ConfigError(f"Project root does not exist: {root}")
            validate_pair(local, backup)
