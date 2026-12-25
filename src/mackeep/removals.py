"""Require approval of the exact set of large deletions before the first write."""

import hashlib
import json
import os
from pathlib import Path

from .application import ApplicationProfile
from .backupstate import BackupState
from .config import ConfigError
from .paths import STATE_DIRECTORY, recovery_directory, under_live_target

MINIMUM = 10
PERCENT = 30
ABSOLUTE = 100


class MassRemoval(ConfigError):
    """An unusually large change needs explicit approval, even with --force."""

    code = "mass_removal"

    def __init__(self, count: int, total: int, token: str) -> None:
        self.details = {"count": count, "total": total, "token": token}
        super().__init__(
            f"Backup would remove {count} of {total} files. Review the preview. Confirm with --allow-removal={token}"
        )


def _leaves(root: str, preserve_projects: bool, selection: set[str] | None) -> set[str]:
    """Restrict named operations to selected trees and previously owned files."""
    ancestors = {str(parent) for path in selection or () for parent in Path(path).parents}
    pending = [(root, selection is None)]
    paths = set()
    while pending:
        directory, include_all = pending.pop()
        with os.scandir(directory) as children:
            for child in children:
                relative = os.path.relpath(child.path, root)
                if relative == STATE_DIRECTORY or (preserve_projects and relative == "Project"):
                    continue
                selected = include_all or (selection is not None and relative in selection)
                if not selected and relative not in ancestors:
                    continue
                if child.is_dir(follow_symlinks=False):
                    if not recovery_directory(child.path):
                        pending.append((child.path, selected))
                elif selected:
                    paths.add(relative)
    return paths


def check_removals(
    state: BackupState,
    profiles: list[tuple[str, ApplicationProfile]],
    *,
    full: bool,
    preserve_projects: bool,
    approval: str | None,
) -> None:
    """Count existing leaves once, including unindexed files in replaced trees."""
    selected = {name for name, _ in profiles}
    protected: set[str] = set()
    previous_owned: set[str] = set()
    if not full:
        for owner, paths in state.owners.items():
            (previous_owned if owner in selected else protected).update(paths)
    entries = [
        (profile, filename, *profile.get_filepaths(filename))
        for _, profile in profiles
        for filename in profile.files
    ]
    selection = None if full else previous_owned | {state.relative(entry[3]) for entry in entries}
    previous = _leaves(state.root, preserve_projects, selection) - protected
    if len(previous) < MINIMUM:
        return
    retained = set()
    for profile, filename, local, backup in entries:
        root = state.relative(backup)
        retained.update(
            os.path.join(root, leaf) if leaf else root
            for leaf in profile.planned_leaves(filename, local)
        )
    candidates = len(previous)
    removed = [path for path in previous - retained if not under_live_target(state.root, path)]
    count = len(removed)
    if count < MINIMUM or (count < ABSOLUTE and count * 100 < candidates * PERCENT):
        return
    token = hashlib.sha256(
        json.dumps([state.root, sorted(selected), sorted(removed)]).encode()
    ).hexdigest()
    if approval != token:
        raise MassRemoval(count, candidates, token)
