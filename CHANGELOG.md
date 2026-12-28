# Changelog

## Unreleased

## 0.34.0 — 2026-12-29

### Added

- Restore selected applications, projects, folders or individual files from one backup. Open
  **Restore…** from any application or project, review conflicts and choose the original locations
  or another folder. Selective restore preserves unrelated local files.

## 0.33.0 — 2026-12-28

### Added

- The new application form suggests an editable identifier as you type. When a library entry
  matches, Mackeep shows a warning and offers a separate identifier for your version.

## 0.32.1 — 2026-12-28

### Changed

- **Save and Close** now saves and closes application and project editors in one click. If saving
  fails, the editor stays open with your changes.

## 0.32.0 — 2026-12-25

### Added

- Application and project editors now ask for confirmation when you choose Save and Close. Save and
  Command-S keep both editors open.
- Optional full version archives with configurable retention. Cloud storage receives one dated
  archive per backup while the newest unpacked copy stays on the Mac.
- Explicit approval for large backup deletions, a local removal preview for restore, and portable
  project definitions with root selection on a new Mac.

### Changed

- Align fields, switches, action bars and list footers across desktop windows. Improve contrast in
  all nine palettes and adapt history to narrow windows.
- Load the application catalog only when needed. Share validated ownership data between successful
  operations, reuse directory traversal rules and spill large pending event batches to disk.
- Release inactive saved editors and decode CLI responses without serializing JSON twice.

### Fixed

- Show complete restore counts for truncated plans, separate local deletions from backup cleanup,
  and distinguish archives saved within the same second.
- Protect live link targets, recovery workspaces, local exclusions and SQLite journals. Reject
  invalid backup rules and report declined link operations with explicit negative confirmation.
- Preserve template rule order on transfer. Keep library selection consistent if removal fails.

## 0.31.5 — 2026-12-22

### Fixed

- Release now checks why GitHub cancelled a job before assigning a runner. This release includes the
  editor sorting changes from the cancelled 0.31.4 release.

## 0.31.4 — 2026-12-22

### Changed

- Application and template editors sort paths and exclusions by name, with folders before files and
  missing items last. The display order preserves the evaluation order of exclusion rules.
- Linux release tests now target Ubuntu 24.04 on x86_64 and ARM64. Release jobs retry automatically
  when GitHub confirms it could not assign a hosted runner.

## 0.31.3 — 2026-12-22

### Changed

- Only version tags start the release workflow. Desktop tests and packaging now share the same macOS
  CLI archive. This release includes the changes from the cancelled 0.31.2 run.

## 0.31.2 — 2026-12-22

### Changed

- This release includes the Desktop and CLI changes from 0.31.0 and 0.31.1. Neither earlier tag
  produced a published release.

## 0.31.1 — 2026-12-22

### Fixed

- Desktop test builds now include the CLI on a clean checkout. This release includes the changes
  from 0.31.0, which was tagged but never published.

## 0.31.0 — 2026-12-22

### Added

- Shared project templates with relative paths, exclusions, project selection and global switches.
- Grey, a neutral dark palette lighter than Charcoal.

### Changed

- Desktop uses its bundled CLI in both build configurations. Homebrew manages the terminal command.
- Application and project details now sort paths and exclusions by name, with existing items first
  and folders before files in each group.
- Desktop shows matched and unmatched exclusions, missing paths, and live operation progress.

### Fixed

- Missing files now show a document icon in application and project details.
- Restore previews detect changes inside source and destination folders. Restores reuse the
  ownership index across applications.
- Library updates roll back the batch if installation fails. The CLI returns JSON for
  `--json --version`.
- Desktop excludes ignored files from size estimates and stops unresponsive discovery queries.

## 0.30.0 — 2026-12-16

### Added

- Mackeep Desktop now installs and updates its own matching CLI. The standalone CLI remains
  available for macOS and Linux.
- Choose from four light and four dark palettes. Drag the divider to resize the list and details.

### Changed

- Refreshed the Desktop icon, navigation, editors, backup history, and settings. The application
  list shows which entries come from the library. Select an entry to see its size.
- The first project edit moves the default definitions from `~/.mackeep.cfg.projects.json` to
  `~/.mackeep-project.json` and keeps the previous contents in `~/.mackeep-project.json.bak`. If
  both configuration files exist, reconcile them before editing.

### Fixed

- Improved detection of Dropbox and Google Drive folders on macOS. Mackeep asks you to choose a
  folder when it finds multiple accounts.
- Reduced delays when opening Projects and corrected Homebrew release asset URLs.

## 0.29.0 — 2026-12-15

### Added

- Back up selected SQLite application databases with committed WAL changes and restore checked
  snapshots. Configure the suggested file extensions in Desktop settings.

### Fixed

- Count files only once in the Desktop size estimate when their parent folder is also selected.

## 0.28.0 — 2026-12-13

### Added

- Show the project settings file location alongside application settings in Desktop.

### Fixed

- Prevent backup and restore from mixing projects that reuse a name or share a Unicode spelling.
- Stop before changing a nonempty project snapshot when its ownership cannot be verified.
- Keep symlink targets in backups and preserve local exclusions during restore conflicts.
- Protect backup files when only path casing changes or backup selection changes during a run.
- Serialize macOS storage operations that use case aliases for the same directory.
- Verify every action in truncated Desktop restore plans.

### Changed

- Refresh projects in the background and align search results, focus outlines and text fields.
- Show restore destinations and distinguish replacements from new entries in Desktop.
- Simplify Desktop action panels, highlight the backup preview, and put storage settings first.
- Align Desktop text fields and move form labels above the input.
- Skip rewriting an unchanged backup index and reduce index validation work.

## 0.27.0 — 2026-11-19

### Changed

- Reconcile the whole backup folder after successful full backups, removing obsolete snapshots and
  unindexed leftovers while preserving service data and protected projects.
- Remove owned backup copies of source entries that no longer exist.

### Fixed

- Keep a previous-version copy of project settings and replace the live file atomically.
- Preserve backups and report missing settings in normal, summary, and JSON backup output.

## 0.26.4 — 2026-11-18

### Fixed

- Show the total size of selected project files and folders in project details.

## 0.26.3 — 2026-11-18

### Fixed

- Show checked items as excluded in the application and project exclusion editors.
- Distinguish files, folders, and missing paths with their icons in project details.

## 0.26.2 — 2026-11-18

### Fixed

- Use project names for backup folders instead of UUIDs.

## 0.26.1 — 2026-11-18

### Fixed

- Match the Projects list and editor layout to Applications, including toolbar placement and the
  settings toggle size.

## 0.26.0 — 2026-11-18

### Added

- Optional Projects tab with independent definitions, root-relative files and exclusions, and
  separate project backup storage. Projects can be created, copied, renamed, disabled, and deleted
  without changing application definitions. Disabling projects retains their settings and backups.

### Fixed

- Include gmailctl configuration and credentials stored under XDG_CONFIG_HOME in backups.
- Explain Full Disk Access requirements when macOS blocks a file operation.
- Report CLI failures clearly when diagnostic output is not valid UTF-8.
