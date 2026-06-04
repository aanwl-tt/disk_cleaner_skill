# Cleanable File Patterns Reference

## Category details

### temp_files — Safe
| Path | Description |
|------|-------------|
| `%TEMP%` | User temp directory |
| `%LOCALAPPDATA%\Temp` | Local app temp files |
| `C:\Windows\Temp` | System temp files |

### browser_cache — Safe
| Path | Description |
|------|-------------|
| `%LOCALAPPDATA%\Google\Chrome\User Data\Default\Cache\Cache_Data` | Chrome cache |
| `%LOCALAPPDATA%\Microsoft\Edge\User Data\Default\Cache\Cache_Data` | Edge cache |
| `%APPDATA%\Mozilla\Firefox\Profiles\*\cache2\*` | Firefox cache |

### package_cache — Safe
| Path | Description |
|------|-------------|
| `%LOCALAPPDATA%\pip\cache` | pip download cache |
| `%APPDATA%\npm-cache` | npm cache |
| `%LOCALAPPDATA%\conda\conda\pkgs` | conda package cache |
| `%LOCALAPPDATA%\yarn\Cache` | yarn cache |
| `%USERPROFILE%\.cache\huggingface` | HuggingFace model cache |
| `%USERPROFILE%\.cache\torch` | PyTorch hub cache |

### windows_update — Moderate
| Path | Description |
|------|-------------|
| `C:\Windows\SoftwareDistribution\Download` | Windows Update downloads |

### old_downloads — Review
Files in `%USERPROFILE%\Downloads` older than 30 days.

### large_files — Review (deep scan only)
Files > 500MB anywhere in `%USERPROFILE%`.

### duplicates — Review (deep scan only)
Files with identical size + MD5 hash in `%USERPROFILE%`.

## Risk levels

- **safe** — auto-generated, can be deleted without impact
- **moderate** — may affect system behavior, confirm with user first
- **review** — requires user judgment, never auto-delete

## Extending the scanner

To add new categories, edit `scripts/scan_disk.py` and add an entry to `CATEGORIES` or
`DEEP_CATEGORIES`. Each entry needs: `label`, `risk`, `description`, and either `paths`
(list of path specs) or custom scan logic.

Path spec format:
- `{"env": "ENV_VAR", "suffix": "subfolder"}` — resolve from environment variable
- `{"fixed": "C:\\absolute\\path"}` — hardcoded path
- Optional `"pattern": "glob"` to filter filenames
