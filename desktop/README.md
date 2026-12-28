# Mackeep desktop

Native SwiftUI front-end for macOS 15+ on Apple Silicon. Install with
`brew install joynik/tap/mackeep`; the CLI is included. See the [installation guide](../INSTALL.md)
for CLI setup and manual disk images.

## What it controls

- **Applications:** add definitions from the built-in library and choose which applications to back
  up. The separate, resizable Library window checks for definition updates and marks them in the
  list; its button shows an update badge. Update changed definitions together or download a new
  definition on its own. Retired definitions stay listed until explicitly removed. Removal only
  hides or deletes the Mackeep definition; application settings and backups stay untouched. Built-in
  definitions must be copied before editing. When creating an application, type its name to generate
  an identifier. Edit it to keep your own identifier when the name changes. A library match shows a
  warning and suggests a separate identifier such as `vscode-custom` or `vscode-custom-2`. The
  original stays available in the library.
- **Editor:** change a custom application's paths and exclusions, and search for its files in known
  locations or with Spotlight. Search uses the text you enter; an empty query does not start a
  search. In both the application and project editors, **Save** (⌘S) keeps the editor open.
  **Save and Close** saves without confirmation and closes the editor only if the save succeeds.
- **Projects:** enable this optional tab in Settings. Create, copy, edit, delete, search, and filter
  independent project definitions. Enter a unique name and an absolute root folder. Enter files,
  folders, and exclusions relative to that root, one per line; `.` selects the entire project. Check
  a project to include it in global backup and restore. There is no library, installation detection,
  or `.config` section. Disabling the feature hides the tab and skips projects, while keeping
  definitions and backups. Deleting a project removes its definition only.
- **Backup/Restore** lets you select a dated archive, preview local removals and approve large
  backup deletions. Enable [version archives](../doc/README.md#full-version-archives) in Settings
  and choose how many to keep. On a new Mac, use **Recover projects** in the empty Projects view to
  import definitions and choose new roots before restoring files.
- **Settings:** storage, shared exclusions, external-path permission, language, and appearance.

Backup configuration lives in the same INI files as the CLI (`~/.mackeep.cfg`, `~/.mackeep/*.cfg`,
or the locations reported by CLI configuration). Language, appearance, and onboarding state are
desktop preferences in `UserDefaults`.

Debug and Release use the bundled tool in `Mackeep.app/Contents/Resources/mackeep-cli/`. The About
panel shows both versions. Desktop checks CLI compatibility before enabling operations. Homebrew
manages the terminal command. See the [installation guide](../INSTALL.md).

Choose Projects → Templates to create shared relative paths and exclusions. Use the same path list
and exclusion editor as Applications. The preview project supplies the folder tree without changing
membership. Select projects in the template editor or templates in the project editor. The switch
suspends the template across projects without disconnecting them. When deleting a template, transfer
its rules to all linked projects or remove the inherited rules. Neither choice deletes files from
disk.

See the [CLI reference](../doc/README.md) for replacement, cleanup, exclusions, and external-path
behavior.

## Selective restore

1. Choose **Restore…** in Backup/Restore. You can also right-click an application or project and
   choose **Restore…** to select it and expand its files.
2. Choose the current backup or one dated archive. Choose **All**, **Applications** or **Projects**.
   Search by name, identifier or path. **Select All** applies to the visible results. Expand several
   items to combine individual files and folders. Changing the category resets the selection.
   Changing the archive starts again with the original context.
3. Choose the original locations or an existing folder. Another folder preserves the backup layout,
   including `Project/<name>/` for projects. Choose replacement, missing files only or a decision
   for each conflict.
4. Check the destination paths, counts and size. Resolve any conflicts and preview again. Choose
   **Restore** to apply the plan. Stopping before a project or application commits discards its
   staged files. Earlier completed items remain restored.

Selective restore leaves other files alone and keeps your backup selection unchanged. If an item is
unavailable, check its definition, exclusions and the archive date. Enable Projects before restoring
projects. On the first screen with nothing selected, **Restore configured items…** opens the
original full restore preview. This mode can remove local files inside restored folders.

## Operations

Selection saves finish before preview or execution; a failed save restores the persisted checkboxes
and prevents that operation. Editing an application does not enable it. Restore confirmation
requires a successful preview for the same application scope. After pending selection saves finish,
the app rechecks the configuration and plan. A changed result refreshes the preview and requires
another confirmation. The bundled CLI compares nested paths and metadata, including changes to local
files since preview. Other processes can still edit files after the check. External edits to an open
definition require reload or explicit overwrite.

Cancellation stops previews immediately. During backup or a full restore, it waits for the current
application to finish, then stops before the next one. This requires a CLI advertising
`supports_safe_cancellation`; older tools have no execution cancel button. Ordinary Quit and logout
wait for preparation to stop or the running CLI to finish safely; older tools are allowed to finish
without a signal. An activity prevents idle system sleep and automatic termination during an
operation. Force Quit, forced shutdown, and power loss are not covered. File-size estimates are
calculated on selection and skip excluded subtrees. The same scan groups rules by matches. Version,
configuration and list queries time out after 20 seconds. Backup and restore remain cooperatively
cancellable. The progress view shows the active application, reported file count and a waiting
indicator after ten seconds without an event.

Dry runs, backups, and restores share an action table with an operation heading. Execution rows come
from CLI events; up to 5,000 rows are shown, with a truncation notice and full-run totals. Backup
tables hide separate conflict rows; restore rows show an overwrite warning icon with a tooltip
beside the copy action. The filter counts displayed rows separately from operation totals. Restore
confirmation lists local removals first. When an older CLI truncates a plan without providing
complete counts, the app reports that limitation. Archives with the same displayed time use a short
identifier or the full filename to distinguish them. On narrow screens, expand a history entry to
select and copy its error message.

History also includes new CLI backup/restore runs, including `backup --summary`, and reloads when
its window opens. History can be cleared from its window without removing backup files. History is
private (`0600`); read/write errors are shown. Before replacing damaged history, the app preserves
it as `history.json.bak` (or a distinct `.bak` file if one exists) in the same directory. The
information icon explains copy mode and the CLI-only link mode.

## Build and test

Use Xcode with a macOS SDK compatible with the sources and
[XcodeGen](https://github.com/yonaskolb/XcodeGen). Release CI currently uses the `xcode-27` runner.
From the repository root:

```bash
make binary    # Prepare the embedded CLI before generating the Xcode project
cd desktop
make build     # Generate the Xcode project and build Debug
make test      # Unit and UI tests
make run       # Build and open the application
```

The unit suite includes a real CLI round trip using the repository's `.venv/bin/python`. Prepare the
existing development environment with `uv sync --locked --dev` from the repository root before
running Swift tests. This integration test uses temporary HOME/storage and never invokes an
installed Mackeep binary. CI runs the unit target separately from UI tests:

```bash
xcodebuild -project MackeepDesktop.xcodeproj -scheme MackeepDesktop \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath build \
  MACKEEP_BUNDLE_IDENTIFIER=com.joynik.mackeep.testing CODE_SIGNING_ALLOWED=NO \
  -only-testing:MackeepDesktopTests test
```

`project.yml` is the source of the generated, untracked Xcode project. Build products live in
`desktop/build/`. Signing defaults refer to the maintainer's Apple Development identity; adjust
signing for your own environment. UI tests need suitable signing and permission to control the app.

`make test` builds a separate `com.joynik.mackeep.testing` application. The scheme sets
`MACKEEP_TESTING=1`: unit tests use injected or disabled CLI discovery and temporary paths, while UI
tests use a temporary HOME with a fixture CLI or the repository CLI for the backup round trip. UI
tests terminate only their test instance. For direct `xcodebuild test`, also set
`MACKEEP_BUNDLE_IDENTIFIER=com.joynik.mackeep.testing`. Never give a test CLI access to production
definitions or backups.

For a local ad-hoc Release build:

```bash
make release XCODEBUILD_FLAGS="CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM="
```

Here `make release` builds the CLI and embeds it in the desktop app. The **repository-root**
`make release` publishes a project release. See [release instructions](../doc/release.md).
`make clean` removes the generated Xcode project and build products.

## Source layout and localization

| Directory | Content |
| --- | --- |
| `Sources/App/` | `MackeepDesktopApp.swift`, `AppEnvironment.swift`, Core, Features, Resources |
| `Tests/Unit/` | Model, configuration, command, and feature tests |
| `Tests/UI/` | Application interaction tests |
| `Tools/languages/` | Translation source files |

After editing translations, run `python3 Tools/apply_translations.py` from `desktop/` and review the
generated `Localizable.xcstrings`. Keep the Python translation sources and string catalog together
in changes.
