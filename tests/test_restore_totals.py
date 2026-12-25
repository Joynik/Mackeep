"""The confirmation must describe all entries even when a plan is truncated."""

import json

import pytest

from tests.test_audit_regressions import run, setup


@pytest.mark.parametrize("detail", ["entries", "files"])
def test_complete_restore_totals(home, capsys, detail):
    setup(home, files="app\nother\nmissing")
    (home / "app").mkdir()
    (home / "app/file").write_text("sample")
    (home / "other").touch()
    assert run("--force", "backup") == 0
    (home / "app/old").touch()
    (home / "other").unlink()
    capsys.readouterr()
    assert run("--json", "restore", "--dry-run", "--max-actions=1", "--detail=" + detail) == 0
    plan = json.loads(capsys.readouterr().out)
    assert plan["summary"]["truncated"]
    assert len(plan["actions"]) == 1
    assert plan["summary"]["restore_totals"] == {"new": 1, "replace": 1, "skip": 1, "remove": 1}
