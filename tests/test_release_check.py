"""Publication requires successful checks for the exact release commit."""

import subprocess

import pytest

from tools import release_check

SHA = "a" * 40
RUN = {
    "id": 42,
    "run_number": 7,
    "head_sha": SHA,
    "head_branch": "master",
    "path": ".github/workflows/check.yaml",
    "event": "push",
    "html_url": "https://example.org/check/42",
    "status": "completed",
    "conclusion": "success",
}


@pytest.fixture
def responses(monkeypatch):
    """Supply recorded API states without network access or wall-clock delays."""
    queue = []
    monkeypatch.setattr(release_check, "api", lambda endpoint: queue.pop(0))
    monkeypatch.setattr(release_check.time, "sleep", lambda seconds: None)
    return queue


def test_atomic_release_owns_its_checks(responses):
    """A deliberately skipped branch workflow never stands in for real checks."""
    assert not release_check.check_master("org/project", SHA, "Mackeep 0.31.2 [release]")
    assert not responses


def test_tag_arrives_before_branch_check(responses):
    """One branch run progresses from missing to queued to successful."""
    responses.extend(
        [
            {"workflow_runs": []},
            {"workflow_runs": [{**RUN, "status": "queued", "conclusion": None}]},
            {**RUN, "status": "in_progress", "conclusion": None},
            RUN,
        ]
    )
    assert release_check.check_master("org/project", SHA)
    assert not responses


def test_successful_check_reused(responses):
    """A later tag uses the completed result immediately."""
    responses.append({"workflow_runs": [RUN]})
    assert release_check.check_master("org/project", SHA)


@pytest.mark.parametrize("outcome", ["failure", "cancelled", "timed_out", "skipped", "neutral"])
def test_latest_unsuccessful_check_stops_release(responses, outcome):
    """An earlier success does not override a failed rerun."""
    responses.append({"workflow_runs": [{**RUN, "run_number": 8, "conclusion": outcome}, RUN]})
    with pytest.raises(SystemExit, match="did not pass"):
        release_check.check_master("org/project", SHA)


def test_standalone_tag_runs_inline_checks(responses):
    """PR, other workflow, branch or commit results cannot authorize publication."""
    unrelated = [
        {**RUN, "event": "pull_request"},
        {**RUN, "path": ".github/workflows/release.yaml"},
        {**RUN, "head_sha": "b" * 40},
        {**RUN, "head_branch": "feature"},
    ]
    responses.extend([{"workflow_runs": unrelated}] * 7 + [{"object": {"sha": "b" * 40}}])
    assert not release_check.check_master("org/project", SHA)


def test_missing_master_check_never_starts_duplicate(responses):
    """Delayed master registration requires a retry instead of duplicate checks."""
    responses.extend([{"workflow_runs": []}] * 7 + [{"object": {"sha": SHA}}])
    with pytest.raises(SystemExit, match="Missing Check"):
        release_check.check_master("org/project", SHA)


def test_lookup_error_stops_release(monkeypatch):
    """Network failures must not masquerade as standalone tags."""

    def fail(*_args, **_kwargs):
        raise subprocess.CalledProcessError(1, "gh")

    monkeypatch.setattr(subprocess, "check_output", fail)
    with pytest.raises(subprocess.CalledProcessError):
        release_check.check_master("org/project", SHA)
