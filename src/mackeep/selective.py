"""Plan leaf-only restores from trusted application and project definitions."""

import hashlib
import json
import os
import shutil
import stat
import sys
from collections.abc import Callable
from dataclasses import dataclass
from itertools import groupby
from pathlib import Path
from typing import Any

from . import sqlite_backup, utils
from .application import ApplicationProfile, Reporter
from .backupstate import BackupState
from .config import ConfigError
from .paths import folded_path, recovery_directory, validate_pair
from .projects import ProjectProfile
from .transaction import Transaction
from .versions import Versions


@dataclass(frozen=True)
class Leaf:
    """A snapshot entry with a destination derived from its owning profile."""

    path: str
    source: Path
    local: Path
    size: int
    directory: bool
    sqlite: bool
    mode: int | None

    def describe(self) -> dict[str, Any]:
        """Expose only the keys needed by the selection tree."""
        return {"path": self.path, "size": self.size, "directory": self.directory}


def _parents(path: Path, root: Path) -> None:
    """Never traverse intermediate links or a retained transaction workspace."""
    if not path.is_relative_to(root) or path == root:
        raise ConfigError(f"Path outside restore root: {path}")
    for parent in reversed(path.parents):
        if parent.is_relative_to(root):
            # macOS presents these system directories through fixed aliases.
            if (
                sys.platform == "darwin"
                and parent in (Path("/var"), Path("/tmp"), Path("/etc"))
                and parent.resolve() == Path("/private") / parent.name
            ):
                continue
            if parent.is_symlink() or recovery_directory(str(parent)):
                raise ConfigError(f"Unsafe restore parent: {parent}")
            if parent.exists() and not parent.is_dir():
                raise ConfigError(f"Expected a directory: {parent}")


def catalog(profile: ApplicationProfile, state: BackupState) -> dict[str, Leaf]:
    """Intersect snapshot ownership with active paths, exclusions and file types."""
    root = Path(state.root)
    indexed = os.path.isfile(state.path)
    owned = set(state.owners.get(profile.app_name, []))
    sidecars = {path + suffix for path in profile.sqlite_files for suffix in sqlite_backup.SUFFIXES}
    result = {}
    for entry in profile.files:
        original, stored = profile.get_filepaths(entry)
        source = Path(os.path.abspath(stored))
        _parents(source, root)
        if not isinstance(profile, ProjectProfile) and source.is_relative_to(root / "Project"):
            continue
        if source.is_symlink():
            raise ConfigError(f"Expected a regular backup root: {source}")
        pending = [(source, Path(original), entry)]
        while pending:
            path, local, relative = pending.pop()
            try:
                info = path.lstat()
            except FileNotFoundError:
                continue
            directory = stat.S_ISDIR(info.st_mode)
            if relative in sidecars or profile.is_excluded(relative, directory):
                continue
            if directory:
                if recovery_directory(str(path)):
                    raise ConfigError(f"Retained recovery data: {path}")
                children = os.listdir(path)
                if children:
                    pending.extend(
                        (
                            path / child,
                            local / child,
                            os.path.normpath(os.path.join(relative, child)),
                        )
                        for child in children
                    )
                    continue
            elif not (stat.S_ISREG(info.st_mode) or stat.S_ISLNK(info.st_mode)):
                raise ConfigError(f"Unsupported backup entry: {path}")
            key = state.relative(str(path))
            if indexed and key not in owned:
                continue
            result[key] = Leaf(
                key,
                path,
                local,
                0 if directory else info.st_size,
                directory,
                os.path.normpath(relative) in profile.sqlite_files,
                state.modes.get(key),
            )
    return result


def _metadata(path: Path) -> list[int] | None:
    try:
        info = path.lstat()
    except FileNotFoundError:
        return None
    return [
        info.st_dev,
        info.st_ino,
        info.st_mode,
        info.st_size,
        info.st_mtime_ns,
        info.st_ctime_ns,
    ]


@dataclass(frozen=True)
class Operation:
    """An exact action reviewed before any writes."""

    owner: str
    leaf: Leaf
    target: Path
    action: str
    before: list[int] | None
    source_info: list[int]
    root: Path

    def row(self) -> dict[str, Any]:
        """Return a standard restore preview or progress event."""
        return {
            "app": self.owner,
            "action": self.action,
            "src": str(self.leaf.source),
            "dst": str(self.target),
            "size_bytes": self.leaf.size,
            "would_overwrite": self.action == "copy" and self.before is not None,
        }

    def check(self) -> None:
        """Detect changed files and redirected parents before staging and commit."""
        _parents(self.leaf.source, self.root)
        _parents(self.target, Path(self.target.anchor))
        if _metadata(self.target) != self.before or _metadata(self.leaf.source) != self.source_info:
            raise ConfigError(f"Restore plan changed: {self.target}")
        if self.leaf.sqlite:
            for path in (self.target, self.leaf.source):
                if path.is_symlink() or any(
                    os.path.lexists(str(path) + suffix) for suffix in sqlite_backup.SUFFIXES
                ):
                    raise ConfigError(f"Close the database and check its journal files: {path}")

    def stage(self, staged: str) -> None:
        """Copy a single leaf, never replace a directory tree."""
        if self.leaf.directory:
            os.mkdir(staged, 0o700)
        elif self.leaf.sqlite:
            sqlite_backup.snapshot(str(self.leaf.source), staged, restoring=True)
        else:
            shutil.copy2(self.leaf.source, staged, follow_symlinks=False)
            if not os.path.islink(staged):
                utils.chmod(staged)
        if self.leaf.mode is not None and not os.path.islink(staged):
            utils.set_mode(staged, self.leaf.mode)


def _destination(leaf: Leaf, folder: Path | None, root: Path, versions: Versions | None) -> Path:
    target = folder / leaf.path if folder else leaf.local
    _parents(target, folder or Path(target.anchor))
    validate_pair(str(target), str(root))
    if versions:
        for reserved in (versions.directory, versions.current, versions.base, versions.target):
            validate_pair(str(target), str(reserved))
    if not leaf.source.is_symlink():
        validate_pair(str(leaf.source), str(target))
    return target


def plan(
    selection: dict[str, list[str]],
    catalogs: dict[str, dict[str, Leaf]],
    request: dict[str, Any],
    state: BackupState,
    versions: Versions | None,
) -> tuple[list[Operation], str]:
    """Validate every selected leaf and bind confirmation to both files' metadata."""
    destination = request.get("destination")
    policy = request.get("policy")
    decisions = request.get("decisions", {})
    if (
        policy not in ("replace", "missing", "ask")
        or not isinstance(decisions, dict)
        or any(type(value) is not bool for value in decisions.values())
    ):
        raise ConfigError("Invalid conflict policy")
    folder = None
    if destination is not None:
        if not isinstance(destination, str) or not os.path.isabs(destination):
            raise ConfigError("Choose an absolute destination folder")
        folder = Path(destination)
        if not folder.is_dir() or folder.is_symlink() or ".." in folder.parts:
            raise ConfigError("Choose an existing destination folder")
        folder = folder.resolve()
        validate_pair(str(folder), state.root)
    result: list[Operation] = []
    targets: dict[str, Operation] = {}
    digest = hashlib.sha256(
        json.dumps([selection, policy, destination, decisions], sort_keys=True).encode()
    )
    for owner in sorted(selection):
        paths = selection[owner]
        if not isinstance(paths, list) or not paths or not all(isinstance(p, str) for p in paths):
            raise ConfigError("Select at least one file per item")
        for key in sorted(set(paths)):
            leaf = catalogs[owner].get(key)
            if leaf is None:
                raise ConfigError(f"File unavailable in this backup: {key}")
            target = _destination(leaf, folder, Path(state.root), versions)
            normalized = folded_path(str(target))
            previous = targets.get(normalized)
            if previous:
                if (
                    previous.leaf.source == leaf.source
                    and previous.target == target
                    and previous.leaf.sqlite == leaf.sqlite
                ):
                    continue
                raise ConfigError(f"Multiple files would restore to {target}")
            before = _metadata(target)
            info = _metadata(leaf.source)
            if info is None:
                raise ConfigError(f"Missing source: {leaf.source}")
            action = "copy"
            if before is not None:
                if (
                    policy == "missing"
                    or (policy == "ask" and decisions.get(str(target)) is False)
                    or stat.S_ISDIR(before[2])
                    and leaf.directory
                ):
                    action = "skip_existing"
                elif policy == "ask" and str(target) not in decisions:
                    action = "conflict"
                elif (
                    stat.S_ISDIR(before[2])
                    or leaf.directory
                    or not (stat.S_ISREG(before[2]) or stat.S_ISLNK(before[2]))
                ):
                    raise ConfigError(f"Cannot replace a different file type: {target}")
            item = Operation(owner, leaf, target, action, before, info, Path(state.root))
            if action == "copy":
                item.check()
            digest.update(
                json.dumps(
                    [item.row(), before, info, leaf.mode, leaf.sqlite], sort_keys=True
                ).encode()
            )
            targets[normalized] = item
            result.append(item)
    if any(str(parent) in targets for path in targets for parent in Path(path).parents):
        raise ConfigError("Overlapping restore destinations")
    return result, digest.hexdigest()


def restore(
    operations: list[Operation],
    report: Reporter,
    cancelled: Callable[[], bool],
) -> None:
    """Commit one owner at a time and keep all unselected siblings in place."""
    for owner, group in groupby(operations, key=lambda item: item.owner):
        if cancelled():
            raise SystemExit(130)
        report("start", {"app": owner, "action": "restore"})
        transaction = Transaction()
        batch = list(group)
        created: list[Path] = []
        committed = False
        try:
            for item in batch:
                if item.action == "copy":
                    if cancelled():
                        raise SystemExit(130)
                    item.check()
                    missing = []
                    for parent in item.target.parents:
                        if parent.exists():
                            break
                        missing.append(parent)
                    for parent in reversed(missing):
                        parent.mkdir(mode=0o700)
                        created.append(parent)
                    transaction.prepare(str(item.target), item.stage)
                    report("stage", {"app": owner, "action": "stage"})
            for item in batch:
                if item.action == "copy":
                    item.check()
                    if item.leaf.sqlite:
                        sqlite_backup.check_closed(str(item.target))
            if cancelled():
                raise SystemExit(130)
            transaction.commit()
            committed = True
        finally:
            transaction.close()
            if not committed:
                for parent in reversed(created):
                    try:
                        parent.rmdir()
                    except OSError as exc:
                        print(
                            f"Could not remove restore directory {parent}: {exc}", file=sys.stderr
                        )
        for item in batch:
            report(item.action, item.row())
        report("done", {"app": owner, "action": "restore"})
    if cancelled():
        raise SystemExit(130)
