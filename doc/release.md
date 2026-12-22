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

The [release workflow](../.github/workflows/release.yaml) checks tag/version agreement and calls the
reusable test workflow on the exact tag. Python tests run on all configured platforms, together with
Swift unit/integration tests. GitHub Actions builds a local CLI for the Desktop test target before
generating the Xcode project. Only after those tests pass does it build and smoke-test the CLI
archives and build the desktop disk image. Desktop extracts the tested macOS archive before Xcode
signs the app. The workflow verifies the embedded CLI signature and version on the mounted image.
Both build jobs must succeed before publication. A plain branch push runs validation workflows but
does not create a release. For a manual workflow run, select the existing version tag; branch runs
skip the release jobs. Runs for the same tag are serialized without cancelling a release already in
progress.

Application definitions also have an independent catalog index. The
[library workflow](../.github/workflows/library.yaml) validates catalog changes on pull requests
and, after a `master` push, publishes `library-manifest.json` to the separate `library-index`
branch. It creates that branch automatically and never commits generated files to `master`. Do not
edit the manifest by hand. Before releasing the new CLI, publish the index with this workflow. CLI
0.25.0 uses the former `master` URL and must be upgraded for the new location.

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
gh workflow run homebrew.yaml --ref master -f release_tag=0.29.0
```

This uses the workflow on master and skips builds and release publication.
