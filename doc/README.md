# Configuration and CLI reference

Start with the [quickstart](../README.md#quickstart) or [installation guide](../INSTALL.md). This
page describes the files and behavior shared by the CLI and desktop application.

## Configuration file location

`--config-file` selects an existing file explicitly; relative paths are relative to HOME. The config
must be inside HOME. Without that option, the first existing file in this order wins:

1. `~/.mackeep.cfg`
2. `$MACKEEP_CONFIG`
3. `$XDG_CONFIG_HOME/mackeep/mackeep.cfg` (default `~/.config/mackeep/mackeep.cfg`)

An ordinary first run creates `~/.mackeep.cfg` and `~/.mackeep/`. The new config uses
`engine = unconfigured`; backup storage waits for the user to choose it. Backup and restore with
`--dry-run` do not create configuration, data, or ownership records. `config` reports the active
config path and resolved storage.

See the [sample config](.mackeep.cfg). Config paths containing spaces do not need shell escaping or
quotes inside the INI file.

## Storage

The storage engine determines the base folder. `directory`, default `Mackeep`, is appended to it. It
must be a nonempty relative path without `.` or `..` components, and its resolved destination must
stay inside the base folder. The base folder must exist before backup; interactive commands ask to
create the backup subdirectory. Desktop authorizes creation of that specific subdirectory when you
start a backup. Standalone JSON commands still require explicit confirmation via `--force` to create
it. A dry run never creates it.

| Engine | Base folder |
| --- | --- |
| `unconfigured` | No storage selected; backup/restore cannot run |
| `file_system` | Explicit `path`, absolute or relative to HOME |
| `dropbox` | Dropbox info.json, a CloudStorage folder, or legacy host.db |
| `google_drive` | My Drive under CloudStorage, or the legacy sync database |
| `icloud` | `~/Library/Mobile Documents/com~apple~CloudDocs` |

```ini
[storage]
engine = file_system
path = dotfiles
directory = Mackeep
```

This stores backups under `~/dotfiles/Mackeep`. The file-system `path` option is required; an empty
value is unconfigured, not HOME. Both HOME-relative paths and `~/...` are accepted. Older configs
without an engine retain the implicit Dropbox behavior. Provider detection depends on the local
client layout; use `file_system` when detection cannot find the folder. Mackeep copies files
locally. The provider handles remote sync. A successful backup confirms the local copy only. For
multiple accounts or an unrecognized localized My Drive folder, select the exact synced folder with
`file_system`. Before restoring on another Mac, wait for sync and download files that are only
available online.

### Full version archives

Enable **Version archives** in desktop Settings or add this section to the main configuration.
Existing configurations keep their storage layout until you enable the option.

```ini
[versions]
enabled = true
keep = 5
```

- With `file_system`, the newest backup stays unpacked in the configured directory. Before replacing
  an indexed backup, Mackeep compresses it into the adjacent `Mackeep.versions` folder. The folder
  name follows the configured directory name.
- With `google_drive`, `dropbox` or `icloud`, Mackeep keeps the unpacked copy in
  `~/.local/share/mackeep/snapshots/<storage-id>/current`. Each successful backup publishes one full
  `.tar.gz` file to the provider's `Mackeep.versions` folder. The sync client handles upload and
  download. Wait for sync before switching computers. A fresh workspace starts from the latest
  archive if available. Remove legacy links before switching. Existing provider folders stay intact.
- `keep` accepts 1 through 100 archives and defaults to 5. Rotation runs after success and includes
  the newest cloud archive. Archives use UTC timestamps and a unique suffix. They are unencrypted.
  Leave space for the current copy, staging, compression and one prepared restore.

In the restore sheet, choose the current local copy or a dated version. The default is the current
copy for local storage and the newest archive for cloud storage. The CLI can pin the same filename
for preview and restore. Substitute an actual filename from the list for `$archive`.

```sh
mackeep-cli versions list
mackeep-cli versions prepare "$archive"
mackeep-cli restore --dry-run --archive="$archive"
mackeep-cli restore --archive="$archive"
```

Preparation unpacks one archive into a local cache and validates its ownership index. A dry run
requires prior preparation and writes nothing. A direct restore prepares the archive automatically.
A successful restore clears the cache. Use `--archive=current` for the unpacked copy or
`--archive=latest` for the newest archive.

### Switching storage

For copy mode, wait for active operations to finish, copy the entire backup folder (including
`.mackeep-state`) to the new storage, and update `[storage]` on each machine. Preview the next
operation before running it. Keep the old folder until you verify the new one. Restore only when you
want to replace local settings with the stored version.

For legacy link mode, first run `mackeep-cli link uninstall` on each machine while the old storage
is accessible. Change storage, then use copy mode or explicitly reinstall links. Changing the config
alone does not retarget links.

## Applications

Use identifiers from `mackeep-cli list`, not display names:

```ini
[applications_to_sync]
git
vim

[applications_to_ignore]
vim
```

- An absent `[applications_to_sync]` means all supported applications.
- A present but empty section means none.
- Ignored applications are removed from the selection.
- Naming an application, such as `mackeep-cli backup vim`, overrides both lists for that command. An
  unsupported name fails before backup data is changed.
- Disabling an application keeps its backup until the next successful full cleanup.

### Custom applications

Create `~/.mackeep/my-editor.cfg`:

```ini
[application]
name = My editor

[configuration_files]
.my-editorrc

[xdg_configuration_files]
my-editor

[xdg_exclude]
my-editor/cache/
```

`my-editor` becomes the CLI identifier. `[configuration_files]` paths are relative to HOME;
`[xdg_configuration_files]` paths are relative to `$XDG_CONFIG_HOME`, default `~/.config`. Prefer
XDG entries to hardcoded `.config`. Directories are recursive; shell glob expansion is not applied
to file entries.

Definition precedence for a matching filename is:

1. `~/.mackeep/`
2. `$XDG_CONFIG_HOME/mackeep/applications/`
3. Built-in `src/mackeep/applications/`

A custom definition replaces the built-in file entirely; it is not merged. Inspect it with
`mackeep-cli show my-editor`, then preview `mackeep-cli --dry-run backup my-editor`. Examples are in
[.mackeep/](.mackeep/).

## Exclusions

Use `[exclude]` for HOME-relative patterns and `[xdg_exclude]` for XDG-relative patterns. Both
sections work globally in `.mackeep.cfg` and per application; global rules precede application rules
within each matcher.

```ini
[exclude]
**/.DS_Store
*.log

[xdg_exclude]
my-editor/cache/
```

| Pattern feature | Meaning |
| --- | --- |
| `*` | Any characters except `/` |
| `?` | One character except `/` |
| `**` | Any characters, including `/` |
| No slash, such as `*.log` | Match a name at any depth |
| A slash, such as `my-editor/cache` | Match relative to the section's root |
| Trailing `/` | Match directories only |
| Leading `!` | Re-include a path excluded by an earlier rule |

Matching is case-sensitive. The last matching rule within a matcher wins. An excluded parent
directory is not walked: re-include the directory before trying to re-include its children. A HOME
exclusion still excludes a path even if an XDG rule would re-include it. Leading absolute-path
patterns are rejected by the config loader. Square brackets are literal characters, not character
classes. Do not assume all Git pattern features are supported.

Patterns normally appear as bare lines. If an INI entry has a value, that value is the pattern:
`cache_rule = my-editor/cache/`. Text after `=` is not a comment describing the pattern.

Backup omits excluded files and cleans their previous tracked backup entries after successful
replacement. Restore preserves excluded local files. If a backup file would replace a directory that
contains local exclusions, restore reports a conflict and leaves the directory in place. Link mode
skips entries containing excluded files because a link cannot filter its target.

Malformed definitions and duplicate or unsupported rules produce warnings in `stderr`. A broken
definition or an unsafe application path blocks operations selecting that application. Main config
errors block backup before replacement. JSON exposes application problems in `error` and main-config
problems in `errors`.

## External paths

By default, absolute application entries, parent traversal (`..`), and sources resolving outside
HOME are rejected. To explicitly allow them:

```ini
[security]
allow_external_paths = true
```

Desktop exposes the same setting under Security. It is unavailable when an older CLI does not
advertise the capability. It does not grant OS permissions or bypass source/destination overlap
checks.

Paths outside HOME map into `.mackeep-external/<absolute-path-without-leading-slash>` inside
storage. Restore uses the absolute local path from the active definition; verify it on each machine.
External XDG roots require this permission, too. Their exclusion patterns remain relative to XDG.
`.mackeep-external` and `.mackeep-state` are reserved backup namespaces.

## Backup and restore behavior

Copy mode prepares fresh replacements beside the destinations before replacing existing data. A
preparation failure leaves previous destinations intact. A commit failure attempts to roll back
changes for that application. Ordinary I/O failures allow other applications to run, but the command
exits nonzero when any application fails. Backup is not incremental: selected entries are copied
again even if their contents have not changed.

Backup replaces existing snapshots and removes obsolete owned entries without confirmation,
including in JSON mode. Restore and legacy link replacements require confirmation; `--force` accepts
them. `--force-no` declines replacements and cleanup, including during backup. A declined copy or
cleanup preserves old data and ownership, counts as skipped in JSON copy results, and makes the
command exit nonzero. Both options together are invalid. Closed stdin counts as a refusal. CLI
rejects superuser execution unless `--root` is explicitly provided.

On macOS, copy permission errors include a Full Disk Access hint for the terminal or, when called by
the desktop app, for MacKeep. The original error is retained.

### Compact backup output

Add `--summary` to show table instead of per-file backup progress:

```bash
mackeep-cli backup --summary
mackeep backup --force --summary
```

The table reports applications processed, succeeded, and failed, plus files copied and paths
skipped. Application totals are distinct from file and path totals. Errors and warnings remain
visible on stderr. Without `--summary`, the existing progress output is unchanged, and `--force`
retains its usual behavior. The option is limited to an actual backup, not a dry run. With `--json`,
backup continues to emit the usual NDJSON events.

New non-JSON CLI backups and restores are saved in private local history, also shown by the desktop
app. Dry runs are not recorded. On macOS the CLI journal is
`~/Library/Application Support/Mackeep/cli-history/`; elsewhere it uses
`$XDG_STATE_HOME/mackeep/cli-history/` (default `~/.local/state/`). The newest 50 runs are retained.
JSON front-ends continue to manage their own history.

`config`, `list`, and `show` remain usable when an automatic cloud-storage lookup fails. `config`
reports the lookup error and an unresolved storage path; filesystem operations require working
storage.

### Cleanup and ownership

Ownership is recorded in `.mackeep-state/owners.json` inside the backup. Data and the index are
updated in the same application transaction. A successful backup removes that application's
previously tracked leaves that are now excluded or no longer listed. Another application's owned
leaves are retained when a shared directory is replaced. Missing sources can remove previously owned
files. Review `stale_in_backup` in the backup preview and `remove_local` in the restore preview.

Before writing, Mackeep asks for approval when at least 10 files and at least 30% of the affected
files would disappear, or when at least 100 files would disappear. Review `backup --dry-run` with
the same selection. Repeat the original command with the reported `--allow-removal=<token>`. The
token binds the storage path, selected applications and removal paths. Even `--force` requires this
approval. JSON reports `mass_removal` with `count`, `total` and `token`.

An old backup without an index is initialized from currently listed definitions, including
configured ignored applications. Paths removed before ownership was recorded cannot be identified
automatically. Files outside replaced paths are not guessed to belong to an application. Inspect old
backups manually when upgrading. Keep the ownership index with the data and do not edit it by hand;
a malformed index refuses cleanup.

### Links, metadata, and limits

Nested symlinks are copied as links, including dangling and cyclic links; their targets are not
traversed. Explicit top-level symlinks copy their target when allowed by path policy. Backup keeps
the target of an existing legacy link in the ownership index without copying it again. Restoring an
absolute symlink does not rewrite its target for a new machine.

Backups retain timestamps and use private permissions: ordinary files use `0600`, owner-executable
files use `0700`, and directories use `0700`. The ownership index also records original permission
bits for copied files and directories; restore reapplies these bits, without setuid, setgid, or
sticky bits. Excluded local entries retain their own permissions. Older backups without recorded
modes retain their stored permissions on restore; missing original modes cannot be recovered. This
does not promise preservation of every ACL or extended attribute across filesystems.

A nonblocking local lock under `~/.local/state/mackeep/locks/` prevents simultaneous writes by the
same user to the same resolved storage. Dry-run creates no lock files. Lock files stay in place and
can be reused after the process exits; they contain no backup data. This lock does not coordinate
different computers or users: wait for cloud sync and finish one operation before starting another.
Transactions are per application, not for the entire command, and are not a power-loss recovery
journal. If rollback fails, temporary previous versions are kept and the error reports their
locations. An ordinary cleanup failure warns with the retained workspace path and continues cleaning
other workspaces; it does not undo a successful commit. Mackeep never automatically deletes
workspaces from a failed rollback. Successful replacement removes the rollback copy. Optional
[full version archives](#full-version-archives) are independent of these temporary files.

### Legacy link mode

| Command | Behavior |
| --- | --- |
| `link install [application]` | Back up local data and replace it with links to storage |
| `link [application]` | Create local links to existing stored data |
| `link uninstall [application]` | Restore copies in place of installed links; keep storage |

Use copy mode for macOS 14+ because symlinked application preferences can fail. An
application-specific uninstall skips the global uninstall confirmation and acts only on that
application's installed links.

## Compatibility with Mackup

Mackup's `.mackup.cfg` and `.mackup/` definitions are not read automatically. Normal commands do not
scan old directories or print migration reminders. Preview migration before creating a fresh Mackeep
config if you intend to preserve the old configuration:

```bash
mackeep-cli migrate --dry-run
mackeep-cli migrate
```

Migration copies the first legacy main config found and legacy custom configs to their Mackeep
locations. It never deletes the originals or overwrites an existing destination. If the detected old
storage uses `Mackup` and no directory is explicitly set, migration writes `directory = Mackup` into
the new copy to keep that storage location. Review the result before backup or restore.

Migration preview does not copy legacy files. Reading a legacy storage config can still initialize
`~/.mackeep/`; it is not the same read-only initialization path as backup/restore dry-run.

## Sensitive files

Backups are unencrypted. Known sensitive HOME/XDG paths are marked by `sensitive` and
`sensitive_reason` in JSON; text copy output summarizes sensitive paths per application, showing up
to ten paths and the full count. Public-key `.pub` files are not marked. Detection is advisory and
does not discover arbitrary secrets inside file contents.

Review the selected paths and storage permissions. See the
[private-key example](syncing-private-keys.md) before overriding key definitions.

## SQLite application backups

Ordinary copying remains the default. In Desktop settings, SQLite is enabled by default so the
application editor can offer a checkbox before matching paths, including files inside selected
folders. The extension list is case-insensitive. Separate entries with commas. A leading dot is
optional. The main configuration defaults are:

```ini
[sqlite]
enabled = true
extensions = db, sqlite, sqlite3, db3, s3db
```

Select each database explicitly. Changing extensions only changes suggestions. Setting
`enabled = false` retains selections but uses ordinary copying, which can miss active WAL changes.
Close applications before using ordinary copying. For CLI use, list database paths in the
application definition, for example `~/.mackeep/example.cfg`:

```ini
[application]
name = Example

[configuration_files]
Library/Example

[sqlite_databases]
Library/Example/store.db

[xdg_sqlite_databases]
example/settings.sqlite
```

Use the usual `mackeep-cli backup example` and `mackeep-cli restore example` commands. The CLI
accepts explicitly marked databases with any extension. Only list the main database. Mackeep creates
a standalone snapshot with SQLite's backup API and runs `PRAGMA quick_check`. It skips associated
`-wal`, `-shm` and `-journal` files, including inside selected directories. A preview estimates
sizes from existing files without opening a database. Invalid, encrypted or unsupported databases
fail the operation instead of falling back to ordinary copying. Each snapshot represents one
database, not a synchronized group of databases.

Quit the application and its background processes before restoring. Mackeep checks for open local
files before committing. Keep the app closed until restore finishes. Restore expects a standalone
snapshot and removes old journals with rollback protection. Use regular files, not symbolic links.
Link operations are unavailable for definitions using SQLite snapshots.

## Projects

Projects are an optional, independent backup list. Application definitions and their HOME/XDG path
policy remain unchanged. Enable projects in Settings, or add this to the main configuration:

```ini
[projects]
enabled = true
```

Each project has a persistent UUID, a unique display name, an absolute `root`, relative `files`,
ordered `exclude` patterns, and an `enabled` checkbox. Paths may be outside HOME. Relative entries
must stay within the project root; `.` selects the whole root. Exclusions use the application's
pattern syntax but are relative to the project root. Application and global HOME/XDG exclusions do
not apply to projects. Nested symbolic links are copied as links, without traversing their targets.

Definitions live in `~/.mackeep-project.json`, beside the main configuration. Mackeep still reads
`~/.mackeep.cfg.projects.json` until the first project edit. Saving that edit preserves the original
as `~/.mackeep-project.json.bak`. If both names exist, reconcile the files before editing. For XDG,
`mackeep.cfg` pairs with `mackeep-project.json`. For other custom config filenames, Mackeep retains
the existing `.projects.json` suffix to keep profiles separate. Existing backups are stored in
`<resolved_backup_dir>/Project/<name>/`, preserving the selected paths relative to the project root.
Names must be unique regardless of case or equivalent Unicode spelling. Backup and restore stop if
another project owns the folder or the ownership index cannot identify a nonempty snapshot. Choose a
different name for a new project. To recover an existing project, restore its original definition
and matching ownership index. Renaming a project keeps its UUID; the next backup uses the new name.
Restore writes into the currently configured root. Deleting a definition keeps source files. Its
snapshot remains until the next successful full backup with projects enabled. Each settings update
keeps the previous JSON with a `.bak` suffix and replaces the live file atomically.

With projects enabled, a successful full or project backup saves definitions and templates in
`.mackeep-state/project-catalog.json`. To recover on a new Mac, enable Projects and select
**Recover projects** in the empty Projects view. Choose the snapshot and check each absolute
destination root. Importing the catalog preserves identifiers and never replaces existing settings.
Restore the files separately from the same snapshot. Older backups without a catalog require the
original settings.

For the CLI, list the catalog first. Replace the example ID with the returned project ID and provide
a root for every project. Append the same `--archive=<filename>` to each command for a dated copy.

```sh
mackeep-cli projects recover
mackeep-cli projects recover --project-data='{"project-id":"/Users/me/Work"}'
mackeep-cli projects restore --dry-run
mackeep-cli projects restore
```

```text
Project root/src/code.py → Backup/Project/<name>/src/code.py
Project root/src/code.py ← Backup/Project/<name>/src/code.py
```

### Shared templates

Each project can reference several template UUIDs in `templates`. Templates have a unique name,
relative `files`, `exclude` patterns and an `enabled` flag. Project and active template rules merge
before preview, backup and restore. Duplicate entries are applied once. Exclusions apply across
sources. Disabling a template preserves its links. Removing a link leaves local entries intact.

```bash
mackeep-cli --json projects templates save --project-data='{"name":"Base","files":[".agents",".env"],"exclude":["cache/"]}'
mackeep-cli --json projects templates list
mackeep-cli --json projects list --catalog
```

Save the template with its existing `id` to edit it. An optional `projects` array replaces its
project links. Omitting it preserves them. The catalog separates local rules from `effectiveFiles`
and `effectiveExclude` for linked projects. To delete a template, use
`mackeep-cli projects templates delete UUID --transfer` to copy rules into each linked project, or
use `--drop` to discard inherited rules. Neither operation touches existing files or snapshots. The
next full backup uses the updated selection. Older CLI versions cannot edit a template catalog.

### Backup scope

Global `backup` and `restore` include checked projects only when `[projects] enabled = true`.
Disabling projects retains all definitions and snapshots. Named application operations stay limited
to that application. The `Project` backup namespace is protected against application entries that
would overwrite existing project data.

After a successful full backup, MacKeep scans the entire backup folder and compares its contents
with the current copied-file manifest. Files, links, and folders outside that manifest are removed,
including leftovers missing from the previous index. The backup folder is exclusively for MacKeep;
unrelated files placed there will also be removed. Shared files remain while an active owner needs
them. Named backups do not sweep the whole storage. MacKeep preserves its state directory and
transaction workspaces containing recovery data. Disabling the Projects feature retains the entire
Project folder; disabling an individual project removes its snapshot on the next successful full
backup with the feature enabled. Dry-run previews cleanup using the planned copied-file manifest
without writing data or the index. Cleanup failures report an error and roll back staged deletions.

If the main config is missing, backup stops without recreating it or deleting existing snapshots. If
project snapshots exist but the project settings file is missing, applications can still be backed
up, but project cleanup is skipped and the operation reports an error. An existing empty project
list is an intentional empty selection. Both normal and `--summary` output show a settings issue
count and a warning after the table; terminals display the warning in red. JSON output reports an
error instead of a successful operation. Copy failures prevent post-backup cleanup. Settings changed
during a backup also prevent post-backup cleanup; retry after saving settings.

```bash
mackeep-cli --json projects list
mackeep-cli --json projects save --project-data='{"name":"Example","root":"/Projects/Example","files":["src","pyproject.toml"],"exclude":["__pycache__/"],"enabled":true}'
mackeep-cli --json --dry-run projects backup
mackeep-cli --json projects backup <UUID>
mackeep-cli --json --dry-run projects restore <UUID>
mackeep-cli --json --force projects restore <UUID>
mackeep-cli --json projects delete <UUID>
```

Save returns the full project list, including generated identifiers. Include `id` when editing; omit
it to create a new independent project. List, save, and delete return a schema 4 JSON array; each
definition includes `schema_version`. Execution and dry-run use the existing event and plan formats.
Project execution events show the display name; ownership uses the persistent identifier.
Project-specific backup and restore also require the feature to be enabled. An explicit UUID selects
one project regardless of its checkbox. Save and delete reject `--dry-run`.

## JSON interface

`--json --version` returns `schema_version` and `version`. JSON output is also supported for
`config`, `list`, `show`, `backup`, `restore`, `migrate`, and library commands. Stdout contains JSON
only; diagnostics go to stderr. No prompts are asked. `--force-no` is implied unless `--force` is
supplied. Check both JSON errors and process exit status.

### Selective restore

Check `supports_selective_restore` in the config response. Send one JSON object on standard input to
`mackeep-cli --json restore --selection --dry-run`. Use the same prepared `--archive` for every step
when restoring a dated copy.

1. Send `{"catalog":true}`. Each item in `items` has an `id`, a `title` and a `files` array. Each
   file has a backup-relative `path`, byte `size` and a `directory` flag for empty directories.
   `unavailable` lists owners without a usable definition or eligible paths. Project IDs use
   `project:<UUID>`. The catalog applies active exclusions and checks ownership when indexed.
2. Send the selected paths under their exact owner IDs. For example, use
   `{"files":{"vim":[".vimrc"]},"policy":"missing"}`. The optional `destination` must name an
   existing absolute folder. It preserves the relative backup layout. Omitting it uses the current
   definitions. No local files outside the selection are removed.
3. Choose `replace`, `missing` or `ask`. For `ask`, send another preview with a `decisions` object
   mapping each conflict's exact `dst` to `true` for replacement or `false` to skip. Review the
   complete list of selected actions. Selective previews include every row regardless of
   `--max-actions` and count only planned copies in `total_bytes`.
4. Add `confirmation` with the final `summary.action_digest` to the same request. Replace
   `--dry-run` with `--force`. A changed plan or unresolved conflict blocks writes. Each owner
   commits separately. A `file` event with action `stage` reports preparation. Committed rows use
   `copy` or `skip_existing`. A stop during staging discards the unfinished owner.

### Library commands

The catalog can be checked and updated independently of a Mackeep release:

```bash
mackeep-cli --json library check
mackeep-cli --json library update
mackeep-cli --json library update vscode
mackeep-cli --json library remove retired-application
```

`update` downloads only changed definitions, or only the named definition when given. Downloaded
files live in `~/.local/share/mackeep/library/` and take precedence over bundled definitions; custom
definitions in `~/.mackeep/` and the XDG applications directory take precedence over both. The
manifest is generated from the definitions by GitHub Actions and published on the separate
`library-index` branch; no generated manifest is committed to `master`.

The response is one schema 4 JSON object containing `revision`, `updates` (`name` and `sha256`),
`new` (`name` and `display_name`), `removed` (retired application names), and `checked_at`.
`library remove` only accepts a definition that has left the upstream catalog. It requires the
application to be deselected first and removes or hides only the Mackeep definition; it does not
delete application settings or backup data. Removal is explicit.

### Schema and configuration

The config response includes `versions_enabled`, `cloud_archives`, `archives` (newest first) and
`archive_directory`. The resolved backup directory points to the unpacked copy.

Current `schema_version` is **4**. Consumers must handle unsupported schema versions rather than
assume deletion semantics from an older response.

```bash
mackeep-cli --json config
```

```json
{
  "schema_version": 4,
  "version": "0.22.1",
  "config_file": "/home/user/.mackeep.cfg",
  "custom_apps_dir": "/home/user/.mackeep",
  "custom_apps_dirs": ["/home/user/.mackeep", "/home/user/.config/mackeep/applications"],
  "errors": [],
  "storage": {
    "engine": "file_system",
    "path": "/home/user/storage",
    "directory": "Mackeep",
    "resolved_backup_dir": "/home/user/storage/Mackeep",
    "exists": true
  },
  "apps_to_sync": ["vim"],
  "apps_to_ignore": [],
  "allow_external_paths": false,
  "storage_configured": true,
  "supports_safe_cancellation": true,
  "global_exclude": [],
  "global_xdg_exclude": []
}
```

`storage_configured` means a nonempty storage path was resolved, not that the folder exists or is
writable. Check `storage.exists` for the backup directory. New configurations use `unconfigured`
with an empty resolved backup path.

`supports_safe_cancellation` is optional for compatibility with older tools. When true, SIGUSR1
requests a stop at a safe boundary. Selective restore can stop while staging. Other operations
finish the current application first. The command emits a `cancelled` error and exits with status
130. This does not interrupt a commit or rollback. Consumers must check this capability before
sending the signal to an older CLI.

### Application descriptions

`--json list` returns an array; `--json show vim` returns one object:

```json
{
  "schema_version": 4,
  "name": "vim",
  "display_name": "Vim",
  "source": "builtin",
  "cfg_path": "/path/to/mackeep/applications/vim.cfg",
  "files": [
    {"path": ".vimrc", "exists": true, "is_dir": false, "sensitive": false, "sensitive_reason": null}
  ],
  "xdg_files": [],
  "exclude": [],
  "xdg_exclude": [],
  "error": null
}
```

The example is shortened; actual definitions may select more paths. `source` is `builtin` or
`custom`; `files` is HOME-relative, `xdg_files` is XDG-relative unless external entries are
explicitly enabled. `error` is null when the definition has no reported problems.

### Dry-run plans

```bash
mackeep-cli --json --dry-run backup vim --detail files --max-actions 5000
```

`--detail entries` (default) summarizes each top-level entry; `files` describes individual files.
Excluded directories remain a single action and are not walked.

```json
{
  "schema_version": 4,
  "actions": [
    {"app": "vim", "action": "copy", "src": "/home/user/.vimrc", "dst": "/home/user/storage/Mackeep/.vimrc", "size_bytes": 128, "sensitive": false, "sensitive_reason": null}
  ],
  "summary": {
    "apps": ["vim"],
    "actions": {"copy": 1},
    "total_actions": 1,
    "total_bytes": 128,
    "files": 1
  }
}
```

| Action | Meaning |
| --- | --- |
| `copy` | Planned copy |
| `conflict` | Destination exists or replacement was declined |
| `skip_missing` | Source is missing |
| `skip_excluded` | Exclusion prevented copying |
| `stale_in_backup` | Stale backup data; `will_remove: true` marks planned cleanup |
| `remove_local` | Local file that a directory restore would remove |
| `error` | Application operation failed |

Detailed exclusion actions can include `reason` with `pattern`, `section`, and `file`. In file
detail, an existing destination is a `conflict` with `would_overwrite: true` instead of `copy`.
Entry detail may report a copy and a conflict for the same entry. Its bytes contribute once to the
summary. Restore marks the copy row with `would_overwrite: true` when the destination already
exists. `summary.files` counts copy actions, not all files in the filesystem.

Restore previews include `summary.restore_totals` with `new`, `replace`, `skip`, and `remove`. Each
copy and its matching conflict count as one replacement. Skips include missing and excluded sources
and any destinations kept during selective restore. Removals refer to local paths. The counts cover
the whole plan at the requested detail level, even when the list is truncated. Older tools can omit
this object.

For ordinary previews, `--max-actions` is a positive retained-action limit, default 5000. If
exceeded, `summary` adds `truncated: true`, `limit`, and `action_digest`. The digest covers all
actions, including omitted rows. Totals cover all visited actions. The limit does not stop traversal
or bound all planning memory. Dry-run does not predict what a later interactive confirmation will
accept.

Restore previews with copy operations also return `action_digest` without truncation. The digest
includes nested source and destination paths, file identity, permissions, size and timestamps. It
skips excluded subtrees and does not follow nested symbolic links. Compare successive previews to
detect changes before confirming a restore. This check does not lock files or hash their contents.

### Execution events and errors

Without `--dry-run`, backup and restore emit NDJSON, one object per line:

```json
{"schema_version": 4, "event": "start", "app": "vim", "action": "backup"}
{"schema_version": 4, "event": "file", "app": "vim", "action": "copy", "src": "/home/user/.vimrc", "dst": "/home/user/storage/Mackeep/.vimrc", "size_bytes": 128, "sensitive": false, "sensitive_reason": null}
{"schema_version": 4, "event": "done", "app": "vim", "action": "backup", "files": 1, "bytes": 128, "skipped": 0}
```

Committed file events are emitted after the application's transaction commits, not as a byte-by-byte
transfer stream. Restore copy events include `would_overwrite`, indicating whether the destination
existed before staging. `done` counters are per application; consumers sum them for a run. `done`
alone does not prove success: a failed application can emit an error event and then `done`, followed
by a final error document and a nonzero process exit.

```json
{"schema_version": 4, "error": {"code": "unsupported_application", "message": "Unsupported application: unknown-app"}}
```

Error codes include `unsupported_application`, `config_error`, and `error`. Unexpected exceptions
also produce a traceback in stderr.

`--json migrate` returns a single object with `schema_version`, `actions`, and `summary`. Actions
are `copy`, `skip`, or `set_directory`, with `src` and `dst` (and `directory` for the latter).
Summary fields are `copied`, `skipped`, `updated`, `total_actions`, and `dry_run`; counts in a
preview describe the plan, while `copied` remains zero.

### Schema changes

- **4:** Adds `allow_external_paths` and `storage_configured`; permits `unconfigured` storage;
  `stale_in_backup` can now mean deletion when `will_remove: true`. Clients must check the flag
  before presenting removal.
- **3:** Adds application `error` and configuration `errors`.
- **2:** Removes `config_file_is_legacy`, `legacy_custom_apps_dirs`, and
  `storage.using_legacy_directory`; adds `custom_apps_dir`.
