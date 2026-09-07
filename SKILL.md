---
name: disk-cleaner
description: >
  Scan disk storage and identify files that can be safely cleaned to free up space.
  Supports scanning, dry-run preview, and actual cleanup with safety controls.
  Use when the user wants to free disk space, clean up their computer, find what's
  taking up storage, identify junk files, manage disk usage, or asks about storage
  cleanup recommendations. Works on Windows with PowerShell.
---

# Disk Cleaner

Analyze disk usage, identify cleanable files, and optionally clean them up.

## Quick reference

```powershell
# Diagnose issues (shows environment, paths, errors)
powershell -ExecutionPolicy Bypass -File scripts/scan_disk.ps1 -Diagnostic

# Scan only
powershell -ExecutionPolicy Bypass -File scripts/scan_disk.ps1

# Deep scan (large files + duplicates)
powershell -ExecutionPolicy Bypass -File scripts/scan_disk.ps1 -Deep

# Preview what would be cleaned
powershell -ExecutionPolicy Bypass -File scripts/scan_disk.ps1 -DryRun -Categories temp_files,browser_cache

# Actually clean safe categories
powershell -ExecutionPolicy Bypass -File scripts/scan_disk.ps1 -Cleanup -Categories temp_files,browser_cache,package_cache

# List all available categories
powershell -ExecutionPolicy Bypass -File scripts/scan_disk.ps1 -ListCategories
```

## Flags

| Flag | Description |
|------|-------------|
| `-Diagnostic` | Run diagnostics to verify environment and paths (use when scan returns 0) |
| `-Deep` | Include large-file and duplicate detection (slower) |
| `-Top N` | Max items per category (default 20) |
| `-Categories cat1,cat2` | Scan specific categories only |
| `-ListCategories` | Show available categories and exit |
| `-Cleanup` | Delete files from selected categories |
| `-DryRun` | Preview what would be deleted without actually deleting |
| `-Force` | Skip confirmation prompts for moderate-risk categories |

Chinese display names are loaded from `scripts/labels.json` when available.

## Troubleshooting

If the scan returns 0 cleanable files:

1. Run with `-Diagnostic` flag to see what paths exist
2. Check if environment variables are set correctly
3. Verify you have read access to target directories
4. Check the `[DIAG]` output for errors or warnings

Common issues:
- **Permission denied**: Run PowerShell as Administrator
- **Path not found**: Check if software is installed (browsers, IDEs, etc.)
- **Empty results**: System may be clean; try `-Deep` flag

## Workflow

1. Run the scan to identify cleanable files.
2. Parse the JSON output: `summary.total_cleanable` for total reclaimable space, `summary.categories_by_risk` for risk grouping, `categories.*` for per-category details.
3. Present results to the user organized by risk tier:
   - **safe** (temp files, caches, logs): recommend direct cleanup.
   - **moderate** (Windows Update cache, Recycle Bin, Windows.old): explain tradeoffs, ask for confirmation.
   - **review** (old downloads, large files, duplicates): present the list for user decision.
4. Run `-DryRun` to preview cleanup, then `-Cleanup` only after user confirms.

## Beyond the script scan (important)

Field experience (2026-09): the script found 3.4 GB while the real reclaim was 29 GB.
The script covers only a fraction — always complement it with:

1. **Directory size ranking** of `%LOCALAPPDATA%`, `%APPDATA%`, and each drive root
   (dirs ≥0.3 GB), then classify each: pure cache / migratable data / app program.
2. **Known-folder redirection**: Desktop/Documents may point anywhere (e.g. `C:\Desktop`).
   Resolve real paths via `HKCU:\...\Explorer\User Shell Folders` before assuming
   `%USERPROFILE%\Desktop`. Redirected folders are often the single biggest win.
3. **Unfinished download patterns** (`*.baiduyun.p.downloading`, `*.td`, `*.crdownload`,
   `*.part`) can be 10+ GB single files — scan user data folders for them.
4. **Residual detection pitfalls**: Steam games register no uninstall entry (check
   `libraryfolders.vdf` first); old/new app versions coexist (e.g. WeChat vs xwechat);
   locked files → delete unlocked siblings, leave locked ones for post-reboot manual delete.
5. **Migration protocol**: copy (robocopy /MT for many small files; node_modules makes
   Explorer appear stuck at 0%) → verify (file count + total size + per-file diff) →
   only then delete the source. Consider excluding node_modules (regenerable via npm install).
6. **Elevation**: DISM/vssadmin/Program Files need admin. Keep elevated steps as a
   separate opt-in phase; offer zero-risk alternatives (move instead of delete).
7. **Temp cleanup**: iterate children with per-item try/catch (in-use files skip
   naturally); measure before/after and report the actual freed amount.

See [references/field_lessons.md](references/field_lessons.md) for the full write-up.

## Cleanup safety rules

- NEVER delete files without explicit user confirmation.
- For `review` tier files, always present the full list and let the user choose.
- Prefer `-DryRun` before `-Cleanup` to show the user what will happen.
- Never pass `-Force` on moderate or review categories unless the user explicitly asks.
- When in doubt, keep the file.

## References

For detailed information about cleanable file patterns, see [references/cleanable_patterns.md](references/cleanable_patterns.md).
