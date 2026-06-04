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

## Cleanup safety rules

- NEVER delete files without explicit user confirmation.
- For `review` tier files, always present the full list and let the user choose.
- Prefer `-DryRun` before `-Cleanup` to show the user what will happen.
- Never pass `-Force` on moderate or review categories unless the user explicitly asks.
- When in doubt, keep the file.

## References

For detailed information about cleanable file patterns, see [references/cleanable_patterns.md](references/cleanable_patterns.md).
