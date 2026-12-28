"""JSON streaming and bounded dry-run reporting."""

import hashlib
import json
import os
import stat
from typing import Any, TextIO

from mackeep import jsonapi
from mackeep.application import ApplicationProfile

DEFAULT_MAX_ACTIONS = 5000


class _JsonReporter:
    """Collect or stream the operations of a command as JSON events."""

    def __init__(
        self,
        stream: TextIO,
        collect: bool = False,
        max_actions: int = DEFAULT_MAX_ACTIONS,
        *,
        restoring: bool = False,
    ) -> None:
        """
        Create a _JsonReporter instance.

        Args:
            stream (TextIO): The stream the JSON is written to.
            collect (bool): Whether the operations are collected instead of
                            being streamed. Used by the dry-run mode, that
                            answers with a single JSON document.
        """
        self.stream: TextIO = stream
        self.collect: bool = collect
        self.actions: list[dict[str, Any]] = []
        self.files: int = 0
        self.bytes: int = 0
        self.skipped: int = 0
        self.max_actions = max_actions
        self.counts: dict[str, int] = {}
        self.total_actions = 0
        self.total_bytes = 0
        self.total_files = 0
        self._last_copy: tuple[Any, Any, Any] | None = None
        self._stale_paths: set[str] = set()
        self._action_digest = hashlib.sha256()
        self._tracked_restore = False
        self.restore_totals = (
            {"new": 0, "replace": 0, "skip": 0, "remove": 0} if restoring else None
        )

    def track_restore(self, path: str, relative: str, profile: ApplicationProfile) -> None:
        """Include nested source and destination changes in the confirmation token."""
        self._tracked_restore = True
        pending = [(path, relative)]
        while pending:
            current, entry = pending.pop()
            try:
                info = os.lstat(current)
            except FileNotFoundError:
                self._action_digest.update(json.dumps([current, None]).encode("ascii"))
                continue
            directory = stat.S_ISDIR(info.st_mode)
            if profile.is_excluded(entry, directory):
                continue
            metadata = [
                current,
                info.st_dev,
                info.st_ino,
                info.st_mode,
                info.st_size,
                info.st_mtime_ns,
                info.st_ctime_ns,
            ]
            self._action_digest.update(json.dumps(metadata).encode("ascii"))
            if directory:
                pending.extend(
                    (os.path.join(current, name), os.path.join(entry, name))
                    for name in sorted(os.listdir(current), reverse=True)
                )

    def summary(self, app_names: set[str]) -> dict[str, Any]:
        """Return complete totals while retaining only a bounded action list."""
        result: dict[str, Any] = {
            "apps": sorted(app_names),
            "actions": dict(self.counts),
            "total_actions": self.total_actions,
            "total_bytes": self.total_bytes,
            "files": self.total_files,
        }
        if self.restore_totals is not None:
            result["restore_totals"] = self.restore_totals
        if self._tracked_restore:
            result["action_digest"] = self._action_digest.hexdigest()
        if self.total_actions > self.max_actions:
            result.update(
                truncated=True,
                limit=self.max_actions,
                action_digest=self._action_digest.hexdigest(),
            )
        return result

    def _count_restore(self, action: str, payload: dict[str, Any]) -> None:
        """Count each destination once, before the action list is capped."""
        if self.restore_totals is None:
            return
        if action == "copy":
            self.restore_totals["replace" if payload.get("would_overwrite") else "new"] += 1
        elif action == "conflict":
            self.restore_totals["replace"] += 1
        elif action in {"skip_missing", "skip_excluded", "skip_existing"}:
            self.restore_totals["skip"] += 1
        elif action == "remove_local":
            self.restore_totals["remove"] += 1

    def __call__(self, action: str, payload: dict[str, Any]) -> None:
        """
        Report an operation.

        Args:
            action (str): The action, e.g. "copy" or "skip_excluded".
            payload (dict): The details of the operation.
        """
        if self.collect:
            if action == "stale_in_backup":
                path = str(payload.get("dst", ""))
                if path in self._stale_paths:
                    return
                self._stale_paths.add(path)
            if action not in {"start", "done"}:
                self.total_actions += 1
                self.counts[action] = self.counts.get(action, 0) + 1
                key = (payload.get("app"), payload.get("src"), payload.get("dst"))
                if action != "conflict" or key != self._last_copy:
                    self.total_bytes += int(payload.get("size_bytes") or 0)
                    self._count_restore(action, payload)
                if action == "copy":
                    self.total_files += 1
                self._last_copy = key if action == "copy" else None
                if len(self.actions) < self.max_actions:
                    self.actions.append(payload)
                self._action_digest.update(
                    (json.dumps(payload, sort_keys=True) + "\n").encode("ascii")
                )
            return

        event: str = "file"
        if action == "start":
            # The counters of the "done" event are the ones of the
            # application, not the ones of the whole run.
            self.files = 0
            self.bytes = 0
            self.skipped = 0
            event = "start"
        elif action == "done":
            event = "done"
        elif action == "error":
            event = "error"
        elif action == "copy":
            self.files += 1
            self.bytes += int(payload.get("size_bytes") or 0)
        elif action.startswith("skip") or action == "conflict":
            self.skipped += 1

        details: dict[str, Any] = dict(payload)
        if action == "done":
            details["files"] = self.files
            details["bytes"] = self.bytes
            details["skipped"] = self.skipped

        jsonapi.emit(
            {"schema_version": jsonapi.SCHEMA_VERSION, "event": event, **details},
            self.stream,
        )
