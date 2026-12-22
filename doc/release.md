# Release

CLI and desktop share a version and are released together. Distribution is through GitHub release
artifacts and Homebrew, not PyPI.

## Release preparation

This document describes MacKeep tooling and distribution.

- Stage new files intended for the release; the release target commits only tracked changes.
- Obtain green CI for the commit being released.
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

## Check and Release

[Check](../.github/workflows/check.yaml) runs on master pushes and pull requests. It groups Ruff,
ty, Markdown, application file endings, Homebrew updater validation, SwiftLint, Python tests,
Desktop tests and installation checks. Desktop builds its embedded CLI before generating the Xcode
project. The Python suite includes the catalog tests. On master, catalog changes also publish
`library-manifest.json` to the separate `library-index` branch.

[Release](../.github/workflows/release.yaml) runs on version tags. The release target adds
`[release]` to the commit subject and atomically pushes master and its version tag. The master run
skips its jobs. Release calls Check inline, running code quality first, Python and Desktop tests
next, then library publication. Only mark commits that are pushed together with their release tag.

For ordinary commits tagged later, Release looks up the latest master Check for the full tagged
commit SHA, including manual master checks. It waits for an active run. Only a successful result
permits packaging. A failure, cancellation, timeout or API error stops Release. Fix the failure and
rerun Check before retrying Release. A pull request result cannot authorize a release.

If a tag arrives first, Release allows one minute for Check to appear. If the commit is the current
master tip and the run is still missing, start Check on master and retry Release. A standalone tag
without a matching master run uses the same Check workflow inline. A manual release uses the
existing tag as its ref.

After verification, Release builds and smoke-tests the standalone archives, embeds the tested macOS
archive in Desktop, checks the mounted image and publishes the assets. It then updates Homebrew. The
test build is never distributed.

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

## Retry only the Homebrew update

Run this from the Mackeep repository with the latest published version tag.

```bash
gh workflow run release.yaml --ref master -f homebrew_tag="$(gh release view --json tagName --jq .tagName)"
```

This uses the workflow on master and skips builds and release publication.
