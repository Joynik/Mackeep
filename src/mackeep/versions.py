"""Compressed snapshots in a separate directory, with one local working tree."""

import gzip
import hashlib
import json
import os
import re
import shutil
import tarfile
import tempfile
from datetime import UTC, datetime
from pathlib import Path
from uuid import uuid4

from .backupstate import BackupState
from .config import Config, ConfigError
from .constants import ENGINE_FS
from .paths import STATE_DIRECTORY, protect_recovery, validate_pair
from .projects import ProjectStore
from .transaction import Transaction

NAME = re.compile(r"mackeep-\d{8}T\d{12}Z-[0-9a-f]{12}\.tar\.gz")
PROJECTS = "project-catalog.json"


class Versions:
    """Separate provider archives, the current snapshot and prepared restores."""

    def __init__(self, config: Config) -> None:
        self.keep = config.archive_count
        self.cloud = bool(self.keep and config.engine != ENGINE_FS)
        self.target = Path(config.fullpath)
        self.directory = self.target.with_name(self.target.name + ".versions")
        identity = hashlib.sha256(os.fsencode(self.target.resolve())).hexdigest()[:24]
        self.base = Path.home() / ".local/share/mackeep/snapshots" / identity
        self.current = self.base / "current" if self.cloud else self.target
        self.cache = self.base / "prepared"
        if self.keep:
            self._validate_paths()

    def _validate_paths(self) -> None:
        for path in (self.directory, self.base, self.current, self.cache):
            if path.is_symlink():
                raise ConfigError(f"Version storage cannot be a symlink: {path}")
        validate_pair(str(self.directory), str(self.current))
        validate_pair(str(self.target), str(self.base))
        validate_pair(str(self.directory), str(self.base))
        if self.cloud:
            validate_pair(str(self.target.parent), str(self.base))

    def validate_entry(self, local: str, backup: str, snapshot: str) -> None:
        """Never copy the archive directory or restore through an archive link."""
        validate_pair(local, str(self.directory))
        if snapshot != str(self.current):
            validate_pair(local, str(self.current))
            if Path(backup).is_symlink() or not Path(backup).resolve().is_relative_to(
                Path(snapshot).resolve()
            ):
                raise ConfigError(f"Invalid restore entry in archive: {backup}")
        if not (
            self.cloud
            and Path(local).is_symlink()
            and Path(local).resolve() == Path(backup).resolve()
        ):
            validate_pair(local, str(self.base))

    def archives(self) -> list[str]:
        """Return only completed MacKeep versions, newest first."""
        if not self.keep or not self.directory.exists():
            return []
        return sorted(
            (
                p.name
                for p in self.directory.iterdir()
                if NAME.fullmatch(p.name) and not p.is_symlink() and p.is_file()
            ),
            reverse=True,
        )

    def seed_current(self) -> None:
        """Start an empty cloud workspace from the last complete snapshot."""
        if self.cloud and not any(self.current.iterdir()) and self.archives():
            tree = self.resolve("latest", prepare=True)
            os.replace(tree, self.current)
            self.discard_prepared()

    def discard_prepared(self) -> None:
        """Remove the temporary restore tree only if it belongs to this cache."""
        if (self.cache / "version.json").is_file() and not self.cache.is_symlink():
            protect_recovery(str(self.cache))
            shutil.rmtree(self.cache)

    def publish(self) -> None:
        """Compress locally before publishing one complete provider file."""
        self._validate_paths()
        protect_recovery(str(self.current))
        state = self.current / STATE_DIRECTORY
        if state.is_symlink() or not (state / "owners.json").is_file():
            raise ConfigError("Cannot archive an unindexed backup")
        self.directory.mkdir(mode=0o700, parents=True, exist_ok=True)
        timestamp = datetime.now(UTC).strftime("%Y%m%dT%H%M%S%fZ")
        name = f"mackeep-{timestamp}-{uuid4().hex[:12]}.tar.gz"
        with tempfile.TemporaryFile() as local:
            with tarfile.open(
                fileobj=local, mode="w:gz", compresslevel=3, dereference=False
            ) as archive:
                for child in sorted(self.current.iterdir()):
                    archive.add(child, arcname=child.name)
            local.seek(0)
            with tempfile.NamedTemporaryFile(
                dir=self.directory, prefix=".upload-", delete=False
            ) as staged:
                try:
                    shutil.copyfileobj(local, staged)
                    staged.flush()
                    os.fsync(staged.fileno())
                    os.replace(staged.name, self.directory / name)
                finally:
                    Path(staged.name).unlink(missing_ok=True)

    def prune(self) -> None:
        """Rotate only after a successful run."""
        for name in self.archives()[self.keep :]:
            (self.directory / name).unlink(missing_ok=True)

    def resolve(self, name: str, *, prepare: bool) -> Path:
        """Prepare one named version, or read the exact previously prepared tree."""
        names = self.archives()
        if name == "latest" and names:
            name = names[0]
        if name not in names:
            raise ConfigError(f"Unknown archive: {name}")
        archive = self.directory / name
        info = archive.stat()
        marker = self.cache / "version.json"
        signature = [name, info.st_size, info.st_mtime_ns]
        tree = self.cache / "tree"
        if (
            marker.is_file()
            and not marker.is_symlink()
            and not tree.is_symlink()
            and tree.is_dir()
            and marker.read_text() == json.dumps(signature)
        ):
            return tree
        if not prepare:
            raise ConfigError(
                f"Prepare the archive before preview: mackeep-cli versions prepare {name}"
            )

        def unpack(path: str) -> None:
            destination = Path(path) / "tree"
            destination.mkdir(parents=True, mode=0o700)
            extract(archive, destination)
            if not (destination / STATE_DIRECTORY / "owners.json").is_file():
                raise ConfigError("Archive has no ownership index")
            BackupState(str(destination))
            (Path(path) / "version.json").write_text(json.dumps(signature))

        protect_recovery(str(self.cache))
        transaction = Transaction()
        try:
            transaction.prepare(str(self.cache), unpack)
            transaction.commit()
        finally:
            transaction.close()
        return tree


def extract(source: Path, destination: Path) -> None:
    """Create only files and directories during unpacking. Install links last."""
    links = []
    try:
        with (
            gzip.open(source, "rb") as compressed,
            tarfile.TarFile(fileobj=compressed, stream=True) as archive,
        ):
            for member in archive:
                path = Path(member.name)
                if path.is_absolute() or ".." in path.parts or not path.parts:
                    raise ConfigError("Invalid archive member")
                target = destination / path
                if member.issym():
                    if path.parts[0] == STATE_DIRECTORY or len(path.parts) == 1:
                        raise ConfigError(f"Invalid archive link: {path}")
                    links.append((target, member.linkname))
                    continue
                if not (member.isdir() or member.isreg()):
                    raise ConfigError(f"Unsupported archive entry: {path}")
                archive.extract(member, destination, filter="data")
                target.chmod(0o700 if member.isdir() or member.mode & 0o100 else 0o600)
            # Reading past the tar end markers validates the gzip checksum and length.
            while compressed.read(1024 * 1024):
                pass
            for target, _ in links:
                target.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
            for target, link in links:
                target.symlink_to(link)
    except (tarfile.TarError, EOFError, gzip.BadGzipFile) as exc:
        raise ConfigError(f"Invalid archive: {source.name}") from exc


def save_catalog(root: Path, store: ProjectStore) -> None:
    """Keep portable definitions in protected state without adding HOME selection."""
    if not store.path.is_file():
        return
    projects, templates = store.records()
    path = root / STATE_DIRECTORY / PROJECTS
    if path.parent.is_symlink() or path.is_symlink():
        raise ConfigError("Invalid project catalog destination")
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=path.parent, mode="w", delete=False) as staged:
        try:
            json.dump({"projects": projects, "templates": templates}, staged)
            staged.flush()
            os.replace(staged.name, path)
        finally:
            Path(staged.name).unlink(missing_ok=True)
