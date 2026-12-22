"""Reuse the master Check for a release, including simultaneous branch and tag pushes."""

import json
import os
import subprocess
import time
from pathlib import Path
from typing import Any


def api(endpoint: str) -> dict[str, Any]:
    """Use the runner's read-only GitHub token. API errors must stop publication."""
    return json.loads(subprocess.check_output(["gh", "api", endpoint], text=True))


def check_master(repository: str, sha: str, message: str = "") -> bool:
    """Wait for master, or request inline checks for a standalone tag."""
    if "[release]" in message.lower():
        # The master push skipped validation. Release must run it inline.
        return False
    repo = f"repos/{repository}"
    endpoint = f"{repo}/actions/workflows/check.yaml/runs?branch=master&head_sha={sha}"
    # GitHub may deliver the tag event before registering the matching branch run.
    for attempt in range(7):
        runs = [
            run
            for run in api(endpoint)["workflow_runs"]
            if run["head_sha"] == sha
            and run["head_branch"] == "master"
            and run["event"] in {"push", "workflow_dispatch"}
            and run["path"] == ".github/workflows/check.yaml"
        ]
        if runs:
            break
        if attempt == 6:
            if api(f"{repo}/git/ref/heads/master")["object"]["sha"] == sha:
                raise SystemExit(
                    "Missing Check for master. Run Check on master, then retry Release."
                )
            return False
        time.sleep(10)

    run = max(runs, key=lambda item: item["run_number"])
    print(f"Waiting for {run['html_url']}", flush=True)
    # The job timeout also bounds the wait for runners queued on GitHub.
    while run["status"] != "completed":
        time.sleep(20)
        run = api(f"{repo}/actions/runs/{run['id']}")
    if run["conclusion"] != "success" or run["head_sha"] != sha:
        raise SystemExit(f"Check did not pass for {sha}: {run['conclusion']}")
    return True


if __name__ == "__main__":
    message = subprocess.check_output(["git", "log", "-1", "--format=%B"], text=True)
    checked = check_master(os.environ["GITHUB_REPOSITORY"], os.environ["GITHUB_SHA"], message)
    with Path(os.environ["GITHUB_OUTPUT"]).open("a", encoding="utf-8") as output:
        print(f"checked={str(checked).lower()}", file=output)
