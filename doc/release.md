# Release

CLI and desktop share a version and are released together. Distribution is through GitHub release
artifacts and Homebrew, not PyPI.

## Release preparation

This document describes MacKeep tooling and distribution.

- Stage new files intended for the release; the release target commits only tracked changes.
- Run `make check` locally.
- Check migration notes for storage, cleanup, configuration, or schema changes.

The repository-root `make release` commits, tags, and pushes. It is a publication command, not a
local build command.

## Publish

From the repository root:

```bash
make release                    # Increment patch
make release BUMP=minor          # Increment minor, reset patch
make release BUMP=major          # Increment major, reset minor/patch
make release VERSION=0.23.0      # Use an exact version
```

Preview the version calculation without changing files:

```bash
uv version --bump minor --dry-run
```

The target runs checks, changes the Python version, synchronizes dependencies and the lockfile,
updates `desktop/project.yml`, commits tracked changes, creates a version tag, and pushes the branch
and tag. It runs `uv sync -U`, which can also update dependencies; review that behavior before using
it for a release requiring a fixed dependency set. It does not automatically stage untracked files.

## Release workflow

Only a new version tag such as `0.31.2` starts Release. Branch pushes and pull requests start no
jobs. The tag must match both CLI and Desktop versions.

```text
Check ┬→ Python tests ──────────┐
      └→ CLI → Desktop tests ───┴→ Library → Desktop → GitHub → Homebrew
```

Desktop tests and packaging extract the same signed macOS CLI archive published on GitHub.

The library index updates only when its inputs change and the tagged commit is still at the tip of
`master`. Release dispatches Retry only if GitHub confirms a hosted runner allocation failure for
every failed job. Successful releases create no Retry run. Retry waits five minutes and checks the
attempt again. It requests only failed jobs and their dependents, up to four total attempts
including manual runs. Queued runs, manual cancellations, and test failures do not trigger another
attempt.

## Artifacts

| Artifact | Platform |
| --- | --- |
| `mackeep-cli-<version>-macos-arm64.tar.gz` | macOS Apple Silicon |
| `mackeep-cli-<version>-linux-x86_64.tar.gz` | Linux x86-64 |
| `mackeep-cli-<version>-linux-arm64.tar.gz` | Linux ARM64 |
| `Mackeep-<version>-macos-arm64.dmg` | Desktop, macOS 15+ on Apple Silicon |

CLI archives contain a directory with the executable and runtime files; keep them together. Python
is not required on the target machine. macOS artifacts are signed ad-hoc, not notarized.

## Build without publishing

`make binary` at the root builds the standalone CLI using Nuitka, installs build tools in
`.build-venv`, and writes `dist-bin/mackeep-cli/`.

For the desktop disk image, run from the root:

```bash
make -C desktop package XCODEBUILD_FLAGS="CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM="
```

This builds Release and writes the image into `dist/`; it does not publish it. See the
[desktop guide](../desktop/README.md) for signing and tests.
