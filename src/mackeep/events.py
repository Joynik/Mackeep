"""Bound the memory used by unpublished transaction events."""

import json
import tempfile
from collections.abc import Iterator
from typing import Any


class PendingEvents:
    """Spill large batches to a private temporary file until commit."""

    def __init__(self) -> None:
        self.stream = tempfile.SpooledTemporaryFile(  # noqa: SIM115 - the transaction closes this in finally
            max_size=1024 * 1024, mode="w+t", encoding="ascii"
        )

    def append(self, item: tuple[str, dict[str, Any]]) -> None:
        self.stream.write(json.dumps(item) + "\n")

    def __iter__(self) -> Iterator[tuple[str, dict[str, Any]]]:
        self.stream.seek(0)
        for line in self.stream:
            action, details = json.loads(line)
            yield action, details

    def close(self) -> None:
        self.stream.close()
