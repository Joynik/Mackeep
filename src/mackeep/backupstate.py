"""Track backup ownership so removed definitions cannot delete shared files."""

import json
import os
import stat
from collections.abc import Iterator
from pathlib import Path
from typing import TYPE_CHECKING

from . import utils
from .config import ConfigError
from .paths import STATE_DIRECTORY, folded_path, inside, same_entry

PERMISSION_BITS = 0o777

if TYPE_CHECKING:
    from .transaction import Transaction


def tree_entries(root: str) -> Iterator[tuple[str, bool]]:
    """Yield relative paths children first. Links and empty folders are leaves."""
    pending = [("", False)]
    while pending:
        suffix, visited = pending.pop()
        if visited:
            yield suffix, False
            continue
        path = os.path.join(root, suffix) if suffix else root
        if os.path.islink(path) or not os.path.isdir(path):
            yield suffix, True
            continue
        children = os.listdir(path)
        if not children:
            yield suffix, True
            continue
        pending.append((suffix, True))
        pending.extend((os.path.join(suffix, name), False) for name in children)


class BackupState:
    """A validated index of leaf paths owned by each backed-up application."""

    def __init__(self, root: str) -> None:
        self.root = root
        self.path = os.path.join(root, STATE_DIRECTORY, "owners.json")
        self.owners: dict[str, list[str]] = {}
        self.modes: dict[str, int] = {}
        self._saved: tuple[dict[str, list[str]], dict[str, int]] | None = None
        self._prepared: tuple[dict[str, list[str]], dict[str, int]] | None = None
        self._other_leaves: tuple[str, set[str]] | None = None
        if os.path.islink(os.path.dirname(self.path)):
            raise ConfigError("The backup ownership index cannot be a symlink")
        if os.path.lexists(self.path):
            if os.path.islink(self.path) or os.path.islink(os.path.dirname(self.path)):
                raise ConfigError("The backup ownership index cannot be a symlink")
            try:
                with open(self.path, encoding="utf-8") as file:
                    data = json.load(file)
            except (ValueError, UnicodeError) as exc:
                raise ConfigError(
                    f"Invalid backup ownership index at {self.path}; "
                    "restore a valid index before retrying",
                ) from exc
            if (
                not isinstance(data, dict)
                or data.get("version") != 1
                or not isinstance(data.get("owners"), dict)
            ):
                raise ConfigError("Invalid backup ownership index; refusing cleanup")
            modes = data.get("modes", {})
            if not isinstance(modes, dict) or any(
                not isinstance(path, str)
                or not path
                or os.path.isabs(path)
                or path == ".."
                or path.startswith(f"..{os.sep}")
                or path == "."
                or os.path.normpath(path) != path
                or path.split(os.sep)[0] == STATE_DIRECTORY
                or type(mode) is not int
                or not 0 <= mode <= PERMISSION_BITS
                for path, mode in modes.items()
            ):
                raise ConfigError("Invalid permissions in backup ownership index")
            self.modes = modes
            for app, paths in data["owners"].items():
                if not isinstance(app, str) or not isinstance(paths, list):
                    raise ConfigError("Invalid backup ownership record")
                for path in paths:
                    if (
                        not isinstance(path, str)
                        or not path
                        or os.path.isabs(path)
                        or path == ".."
                        or path.startswith(f"..{os.sep}")
                        or path == "."
                        or os.path.normpath(path) != path
                    ):
                        raise ConfigError("Unsafe path in backup ownership index")
                    if path.split(os.sep)[0] == STATE_DIRECTORY:
                        raise ConfigError("The ownership index cannot own itself")
                self.owners[app] = paths
            self._saved = self.owners.copy(), self.modes.copy()

    def relative(self, path: str) -> str:
        """Return a safe path relative to the backup root."""
        if not inside(path, self.root):
            raise ConfigError(f"Backup path leaves storage: {path}")
        return os.path.relpath(path, self.root)

    def others(self, app: str) -> set[str]:
        """Return leaf entries owned by other applications."""
        if self._other_leaves is None or self._other_leaves[0] != app:
            self._other_leaves = (
                app,
                {path for owner, paths in self.owners.items() if owner != app for path in paths},
            )
        return self._other_leaves[1]

    def accept_commit(self) -> None:
        """Advance the shared in-memory index only after the transaction succeeds."""
        if self._prepared:
            self.owners, self.modes = self._prepared
            self._saved = self.owners, self.modes.copy()
            self._prepared = None
        self._other_leaves = None

    def keep_previous(self, app: str, root: str, owned: set[str]) -> None:
        """Retain ownership when an entry was skipped or replacement declined."""
        owned.update(
            path for path in self.owners.get(app, []) if inside(os.path.join(self.root, path), root)
        )

    def preserve_shared(self, app: str, destination: str, staged: str) -> None:
        """Keep other applications' leaves during replacement of a shared tree."""
        depth = len(Path(destination).parts)
        destination_key = folded_path(destination)
        staged_root = os.path.realpath(staged)
        for path in self.others(app):
            previous = os.path.join(self.root, path)
            if inside(previous, destination):
                suffix = os.path.relpath(previous, destination)
            elif inside(folded_path(previous), destination_key):
                parts = Path(previous).parts
                if len(parts) < depth or not same_entry(os.path.join(*parts[:depth]), destination):
                    continue
                suffix = os.path.join(*parts[depth:]) if len(parts) > depth else "."
            else:
                continue
            if not os.path.lexists(previous):
                continue
            target = staged if suffix == "." else os.path.join(staged, suffix)
            if suffix != ".":
                expected_parent = os.path.join(staged_root, os.path.dirname(suffix)).rstrip(os.sep)
                if os.path.realpath(os.path.dirname(target)) != expected_parent:
                    raise ConfigError(f"Cannot preserve shared backup entry through a link: {path}")
            if not os.path.lexists(target):
                utils.copy(previous, target, preserve_link=True)

    def prune_empty_parents(self, app: str, owned: set[str]) -> None:
        """Remove obsolete empty directories after all temporary versions are gone."""
        for path in set(self.owners.get(app, [])) - owned - self.others(app):
            parent = os.path.dirname(os.path.join(self.root, path))
            while parent != self.root and inside(parent, self.root):
                try:
                    os.rmdir(parent)
                except OSError:
                    break
                parent = os.path.dirname(parent)

    def save(
        self,
        transaction: Transaction,
        app: str | None,
        paths: set[str],
        *,
        remove: frozenset[str] = frozenset(),
    ) -> None:
        """Stage the updated index in the same transaction as the data."""
        owners = {owner: leaves for owner, leaves in self.owners.items() if owner not in remove}
        if app is not None:
            owners[app] = sorted(paths)
        leaves = {path for entries in owners.values() for path in entries}
        retained = set(leaves)
        for leaf in leaves:
            parent = os.path.dirname(leaf)
            while parent and parent not in retained:
                retained.add(parent)
                parent = os.path.dirname(parent)
        modes = {path: mode for path, mode in self.modes.items() if path in retained}
        if self._saved == (owners, modes):
            return
        payload = json.dumps({"version": 1, "owners": owners, "modes": modes}, indent=2) + "\n"

        def write(destination: str) -> None:
            Path(destination).write_text(payload, encoding="utf-8")
            os.chmod(destination, 0o600)

        transaction.prepare(self.path, write)
        self._prepared = owners, modes

    def record_entries(self, source: str, staged: str, destination: str, owned: set[str]) -> None:
        """Capture ownership and original permissions in one staging traversal."""
        for suffix, leaf in tree_entries(staged):
            path = os.path.join(staged, suffix) if suffix else staged
            target = os.path.join(destination, suffix) if suffix else destination
            key = self.relative(target)
            if leaf:
                owned.add(key)
            if not os.path.islink(path):
                original = os.path.join(source, suffix) if suffix else source
                try:
                    mode = os.stat(original).st_mode
                except FileNotFoundError:
                    continue
                self.modes[key] = stat.S_IMODE(mode) & PERMISSION_BITS
