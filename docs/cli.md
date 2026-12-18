# shmulsidian CLI

`shmulsidian` scaffolds a new vault and imports notes from one vault into
another without ever overwriting anything. It is shipped by this pack:
`packages.<system>.shmulsidian-cli`, and also included in
`packages.<system>.default` (so `programs.shmulsidian.enable = true` installs it).

## Synopsis

```
shmulsidian init <dir> --purpose personal|group|test [--git] [--force-into-empty]
shmulsidian import <src-vault> <dst-vault> [--apply] [--report FILE]
                   [--attachments DIR] [--allow-dirty]
shmulsidian merge  ...        # alias of import
shmulsidian --help | --version
```

## init

Creates a vault skeleton in `<dir>`: the PARA folders, a `README.md` that states
the vault's purpose, and a `.gitignore`. `--purpose` is required.

- `personal`: README for a one-person knowledge vault.
- `group`: README for a shared vault, plus a `CONTRIBUTING.md` stub.
- `test`: README for a throwaway vault, plus a marker file.
- `--git` runs `git init` in the new vault (no commit is made).
- A non-empty directory is refused. `--force-into-empty` allows an existing
  directory that is empty.

All validation happens before anything is written. No network is used.

## import / merge

Copies notes (`*.md`) and attachments from `<src-vault>` into `<dst-vault>`.

### Guarantees

- **dry-run is the default.** Without `--apply` nothing is written to the
  destination; the report is printed (and optionally saved).
- `--apply` is required to write.
- It never overwrites and never deletes anything in the destination, and never
  modifies the source.
- A note whose path is free in the destination is copied as-is.
- A note with identical content (sha256) at the same path is skipped silently.
- A note at the same path with different content is a conflict: both are kept
  and the incoming copy is named `name (imported-<src>).md`, where `<src>` is
  the source vault's directory name.
- Running it twice is idempotent: the second run finds everything identical.
- It never runs `git add`, `git commit` or `git stash`; with `--apply` on a git
  destination you review the result with `git diff` and commit yourself.
- `.obsidian/`, `.git/` and `.trash/` are ignored in both vaults.
- `--apply` refuses a destination with uncommitted git changes unless you pass
  `--allow-dirty`. Commit or stash first.
- Paths containing a newline or tab are skipped and listed in the report.

### Attachments

EVERY non-`.md` file in the source (pdf, html, images, ...) is imported flat
into the attachments directory (default `05_Attachments`, change it with
`--attachments DIR`, a path relative to the destination). Attachments are
de-duplicated by sha256: identical content is stored once. The same file name
with different content gets a hash suffix. Links in imported notes that point at
attachments are rewritten to the new location.

### Link rewriting

Inside imported notes, links are rewritten when the target they name moved or was
renamed:

- wikilinks `[[target]]` and embeds `![[target]]` (aliases and headings kept);
- markdown links `[text](path)` and `![alt](path)` are rewritten to vault-root
  relative paths.

Links that cannot be resolved against the source are left untouched and listed
as `unresolved` in the report.

### Report

Printed to stdout, and written to `--report FILE` when given (the file must not
exist and must be outside both vaults):

```
mode: dry-run
src: ...
dst: ...
new: N                    # notes
identical: N
conflict: N
attachments new: N        # attachments are counted separately
attachments identical: N
attachments conflict: N
links rewritten: N
unresolved links: N
skipped: N
  <one detail line per new/conflict/attachment/unresolved/skipped item>
```

### Exit codes

| Code | Meaning |
|------|---------|
| 0 | success (including a dry-run) |
| 1 | refused or failed (dirty destination, non-empty init dir, unwritable report, ...) |
| 2 | usage error |

## Try it on your own vault

Start with a dry-run. It writes nothing to either vault:

```sh
shmulsidian import <other-vault> <your-vault> --report <file-outside-both-vaults>
```

Read the report. Before using `--apply`, commit or stash your vault, because
`--apply` refuses a dirty destination. Then, only once the report looks right:

```sh
shmulsidian import <other-vault> <your-vault> --apply
git -C <your-vault> diff        # review; new files: git status
```

Nothing is committed for you.
