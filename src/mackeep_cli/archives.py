"""Archive selection and portable project recovery commands."""

import json
import os
from pathlib import Path
from typing import TYPE_CHECKING, Any, TextIO

from mackeep import jsonapi, versions
from mackeep.config import ConfigError
from mackeep.projects import ProjectStore

if TYPE_CHECKING:
    from mackeep_cli.main import _Context


def version_command(ctx: _Context, args: dict[str, Any], stream: TextIO | None) -> bool:
    """Keep archive preparation separate from read-only preview."""
    manager = ctx.versions
    root = ctx.mckp.mackeep_folder
    if not root:
        raise ConfigError("Storage is not configured")
    if args["versions"] and args["list"]:
        names = manager.archives() if manager else []
        if stream:
            jsonapi.emit({"schema_version": jsonapi.SCHEMA_VERSION, "archives": names}, stream)
        else:
            for name in names:
                print(name)
        return True
    if args["prepare"] and ctx.dry_run:
        raise ConfigError("Archive preparation writes a local copy")
    choice = (
        args.get("<archive>")
        or args.get("--archive")
        or ("latest" if manager and manager.cloud else "current")
    )
    if choice != "current":
        if not manager:
            raise ConfigError("Enable version archives first")
        ctx.mckp.snapshot = str(manager.resolve(choice, prepare=not ctx.dry_run))
        if args["prepare"]:
            if stream:
                jsonapi.emit(
                    {"schema_version": jsonapi.SCHEMA_VERSION, "path": ctx.mckp.snapshot}, stream
                )
            return True
    elif args["prepare"]:
        raise ConfigError("Choose an archive filename")
    if args["recover"]:
        store = ProjectStore(ctx.mckp.config.config_path)
        if any(os.path.lexists(path) for path in store.paths):
            raise ConfigError("Project settings already exist")
        mapping = args.get("--project-data")
        if ctx.dry_run and mapping:
            raise ConfigError("Use projects recover without a mapping to preview")
        data = store.recover(
            Path(ctx.mckp.mackeep_folder) / ".mackeep-state" / versions.PROJECTS,
            json.loads(mapping) if mapping else None,
        )
        if stream:
            jsonapi.emit(data, stream)
        else:
            print(json.dumps(data, indent=2))
        return True
    return False
