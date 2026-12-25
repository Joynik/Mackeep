"""Resolve application entries without allowing backup paths to escape storage."""

import os
import unicodedata
from pathlib import Path

from .config import ConfigError

EXTERNAL_DIRECTORY = ".mackeep-external"
STATE_DIRECTORY = ".mackeep-state"


def inside(path: str, root: str) -> bool:
    """Return whether a normalized path is within a root."""
    root = os.path.abspath(root)
    return (
        os.path.commonpath(
            (os.path.abspath(path), root),
        )
        == root
    )


def folded_path(path: str) -> str:
    """Return a comparison key for paths on case-insensitive volumes."""
    return unicodedata.normalize("NFD", path).casefold()


def same_entry(first: str, second: str) -> bool:
    """Recognize alternate spellings of one directory entry, excluding hard links."""
    if first == second:
        return True
    if folded_path(first) != folded_path(second):
        return False
    try:
        if not os.path.samestat(os.lstat(first), os.lstat(second)):
            return False
        first_parent, first_name = os.path.split(first)
        second_parent, second_name = os.path.split(second)
        if first_name != second_name:
            names = os.listdir(first_parent)
            if first_name in names and second_name in names:
                return False
        return same_entry(first_parent, second_parent)
    except FileNotFoundError:
        return False


def entry_paths(
    entry: str,
    backup: str,
    *,
    allow_external: bool = False,
) -> tuple[str, str]:
    """Map a local entry to a contained backup path.

    Args:
        entry: A HOME-relative or explicitly enabled external path.
        backup: The backup root.
        allow_external: Whether external sources are allowed.

    Returns:
        The absolute local path and backup path.
    """
    home = os.path.expanduser("~")
    local = os.path.abspath(os.path.join(home, entry))
    external = os.path.isabs(entry) or ".." in Path(entry).parts
    if external and not allow_external:
        raise ConfigError(f"External paths are disabled: {entry}")
    if inside(local, home):
        relative = os.path.relpath(local, home)
        if relative.split(os.sep)[0] in {EXTERNAL_DIRECTORY, STATE_DIRECTORY}:
            raise ConfigError(f"Reserved backup path: {entry}")
    else:
        if not allow_external:
            raise ConfigError(f"External paths are disabled: {entry}")
        relative = os.path.join(EXTERNAL_DIRECTORY, local.lstrip(os.sep))
    return local, os.path.join(backup, relative)


def validate_pair(source: str, destination: str) -> None:
    """Reject overlapping paths, hard links, and unsafe destination parents."""
    source = os.path.realpath(source)
    destination = os.path.realpath(destination)
    if inside(source, destination) or inside(destination, source):
        raise ConfigError(f"Source and destination overlap: {source} and {destination}")
    if (
        os.path.exists(source)
        and os.path.exists(destination)
        and os.path.samefile(source, destination)
    ):
        raise ConfigError(f"Source and destination are the same file: {source}")


def live_target(root: str, relative: str) -> bool:
    """Recognize installed legacy links even when their definition is gone."""
    first, _, rest = relative.partition(os.sep)
    local = (
        os.path.join(os.sep, rest)
        if first == EXTERNAL_DIRECTORY
        else os.path.expanduser(os.path.join("~", relative))
    )
    return os.path.islink(local) and os.path.realpath(local) == os.path.realpath(
        os.path.join(root, relative)
    )


def under_live_target(root: str, relative: str) -> bool:
    """Protect an installed link and every descendant of its target."""
    path = Path(relative)
    return any(live_target(root, str(part)) for part in (path, *path.parents) if part != Path("."))


def recovery_directory(path: str) -> bool:
    """Recognize a previous transaction including partially committed replacements."""
    return os.path.basename(path).startswith(".mackeep-") and any(
        os.path.lexists(os.path.join(path, part)) for part in ("previous", "failed", "new")
    )


def protect_recovery(destination: str) -> None:
    """Refuse to replace a parent of recoverable data."""
    if os.path.islink(destination) or not os.path.isdir(destination):
        return
    pending = [destination]
    while pending:
        path = pending.pop()
        if recovery_directory(path):
            raise ConfigError(f"Recover previous data before replacing {destination}: {path}")
        with os.scandir(path) as children:
            pending.extend(child.path for child in children if child.is_dir(follow_symlinks=False))
