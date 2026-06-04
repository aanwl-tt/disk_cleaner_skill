param(
    [switch]$Deep,
    [int]$Top = 20,
    [string]$Categories = "",
    [switch]$ListCategories,
    [switch]$Cleanup,
    [switch]$DryRun,
    [switch]$Force,
    [switch]$Diagnostic
)

# ── Load labels (optional Chinese translations) ────────────────────────

$labelsPath = Join-Path $PSScriptRoot "labels.json"
$labels = @{}
if (Test-Path $labelsPath) {
    try { $labels = Get-Content $labelsPath -Raw -Encoding UTF8 | ConvertFrom-Json } catch {}
}

# ── Helpers ─────────────────────────────────────────────────────────────

function Format-FileSize([long]$Bytes) {
    if ($Bytes -ge 1TB) { return "{0:N1} TB" -f ($Bytes / 1TB) }
    if ($Bytes -ge 1GB) { return "{0:N1} GB" -f ($Bytes / 1GB) }
    if ($Bytes -ge 1MB) { return "{0:N1} MB" -f ($Bytes / 1MB) }
    if ($Bytes -ge 1KB) { return "{0:N1} KB" -f ($Bytes / 1KB) }
    return "$Bytes B"
}

function Get-DisplayName([string]$CatId) {
    if ($labels.PSObject.Properties.Name -contains $CatId -and $labels.$CatId.label) {
        return $labels.$CatId.label
    }
    return $CatId
}

function Write-Diag([string]$Message) {
    if ($Diagnostic) {
        Write-Host "[DIAG] $Message" -ForegroundColor Cyan
    }
}

function Write-DiagSuccess([string]$Message) {
    if ($Diagnostic) {
        Write-Host "[DIAG OK] $Message" -ForegroundColor Green
    }
}

function Write-DiagWarning([string]$Message) {
    if ($Diagnostic) {
        Write-Host "[DIAG WARN] $Message" -ForegroundColor Yellow
    }
}

function Write-DiagError([string]$Message) {
    if ($Diagnostic) {
        Write-Host "[DIAG ERROR] $Message" -ForegroundColor Red
    }
}

function Get-FilesInDirectory([string]$Dir, [string]$Pattern = "", [int]$MaxFiles = 50000) {
    $results = [System.Collections.ArrayList]::new()

    if (-not (Test-Path $Dir -ErrorAction SilentlyContinue)) {
        Write-DiagWarning "Directory not found: $Dir"
        return $results
    }

    if (Test-Path $Dir -PathType Leaf -ErrorAction SilentlyContinue) {
        $f = Get-Item $Dir -ErrorAction SilentlyContinue
        if ($f) {
            [void]$results.Add(@{ Path = $f.FullName; Size = $f.Length; MTime = $f.LastWriteTime })
        }
        return $results
    }

    Write-Diag "Scanning directory: $Dir"

    try {
        # Get files directly in this directory
        $getChildItemParams = @{
            Path = $Dir
            ErrorAction = 'SilentlyContinue'
        }

        if ($Pattern) {
            $getChildItemParams.Filter = $Pattern
        }

        $items = Get-ChildItem @getChildItemParams
        $count = 0

        foreach ($item in $items) {
            if ($results.Count -ge $MaxFiles) { break }

            if ($item.PSIsContainer) {
                # Recursively scan subdirectories
                $subFiles = Get-FilesInDirectory -Dir $item.FullName -Pattern $Pattern -MaxFiles ($MaxFiles - $results.Count)
                foreach ($subFile in $subFiles) {
                    if ($results.Count -ge $MaxFiles) { break }
                    [void]$results.Add($subFile)
                }
            } else {
                [void]$results.Add(@{
                    Path = $item.FullName
                    Size = $item.Length
                    MTime = $item.LastWriteTime
                })
                $count++
                if ($count % 1000 -eq 0) {
                    Write-Diag "  Found $count files so far..."
                }
            }
        }
    } catch {
        Write-DiagError "Error scanning $Dir : $($_.Exception.Message)"
    }

    return $results
}

# ── Category definitions ───────────────────────────────────────────────

$categoriesDef = [ordered]@{
    temp_files = @{
        Label = "Temp Files"; Risk = "safe"
        Desc = "System and application temporary files, safe to delete"
        Paths = @(
            @{ Env = "TEMP" },
            @{ Env = "LOCALAPPDATA"; Suffix = "Temp" },
            @{ Fixed = "C:\Windows\Temp" }
        )
    }
    browser_cache = @{
        Label = "Browser Cache"; Risk = "safe"
        Desc = "Browser cache files, will be rebuilt automatically"
        Paths = @(
            @{ Env = "LOCALAPPDATA"; Suffix = "Google\Chrome\User Data\Default\Cache\Cache_Data" },
            @{ Env = "LOCALAPPDATA"; Suffix = "Google\Chrome\User Data\Default\Code Cache" },
            @{ Env = "LOCALAPPDATA"; Suffix = "Microsoft\Edge\User Data\Default\Cache\Cache_Data" },
            @{ Env = "LOCALAPPDATA"; Suffix = "Microsoft\Edge\User Data\Default\Code Cache" },
            @{ Env = "APPDATA"; Suffix = "Mozilla\Firefox\Profiles" }
        )
    }
    package_cache = @{
        Label = "Package Manager Cache"; Risk = "safe"
        Desc = "npm/pip/conda and other package manager caches"
        Paths = @(
            @{ Env = "LOCALAPPDATA"; Suffix = "pip\cache" },
            @{ Env = "APPDATA"; Suffix = "npm-cache" },
            @{ Env = "LOCALAPPDATA"; Suffix = "conda\conda\pkgs" },
            @{ Env = "LOCALAPPDATA"; Suffix = "yarn\Cache" },
            @{ Env = "USERPROFILE"; Suffix = ".cache\huggingface" },
            @{ Env = "USERPROFILE"; Suffix = ".cache\torch" }
        )
    }
    windows_update = @{
        Label = "Windows Update Cache"; Risk = "moderate"
        Desc = "Windows Update downloaded installer cache"
        Paths = @(@{ Fixed = "C:\Windows\SoftwareDistribution\Download" })
    }
    thumbnail_cache = @{
        Label = "Thumbnail Cache"; Risk = "safe"
        Desc = "Windows Explorer thumbnail cache"
        Paths = @(@{ Env = "LOCALAPPDATA"; Suffix = "Microsoft\Windows\Explorer" })
        Filter = "thumbcache_*.db"
    }
    error_reports = @{
        Label = "Error Reports"; Risk = "safe"
        Desc = "Windows Error Reporting files"
        Paths = @(@{ Env = "LOCALAPPDATA"; Suffix = "Microsoft\Windows\WER" })
    }
    recycle_bin = @{
        Label = "Recycle Bin"; Risk = "moderate"
        Desc = "Files in Recycle Bin, cannot be recovered after emptying"
        Paths = @(@{ Fixed = 'C:\$RECYCLE.BIN' })
    }
    old_downloads = @{
        Label = "Old Downloads"; Risk = "review"
        Desc = "Files in Downloads folder older than 30 days"
        Paths = @(@{ Env = "USERPROFILE"; Suffix = "Downloads" })
        AgeDays = 30
    }
    crash_dumps = @{
        Label = "Crash Dumps"; Risk = "safe"
        Desc = "Application crash dump files"
        Paths = @(
            @{ Fixed = "C:\Windows\Minidump" },
            @{ Fixed = "C:\Windows\MEMORY.DMP" }
        )
    }
    log_files = @{
        Label = "Log Files"; Risk = "safe"
        Desc = "System and application log files"
        Paths = @(
            @{ Fixed = "C:\Windows\Logs" },
            @{ Env = "LOCALAPPDATA"; Suffix = "CrashDumps" }
        )
        Filter = "*.log"
    }
    windows_old = @{
        Label = "Windows.old"; Risk = "moderate"
        Desc = "Previous Windows installation files (left after upgrade)"
        Paths = @(@{ Fixed = "C:\Windows.old" })
    }
    ide_cache = @{
        Label = "IDE Cache"; Risk = "safe"
        Desc = "IDE and editor cache/index files"
        Paths = @(
            @{ Env = "LOCALAPPDATA"; Suffix = "JetBrains" },
            @{ Env = "APPDATA"; Suffix = "Code\Cache" },
            @{ Env = "APPDATA"; Suffix = "Code\CachedData" }
        )
    }
}

$deepCategoriesDef = [ordered]@{
    large_files = @{
        Label = "Large Files (>500MB)"; Risk = "review"
        Desc = "Large files taking significant space, review individually"
        MinSizeMB = 500
    }
    duplicates = @{
        Label = "Duplicate Files"; Risk = "review"
        Desc = "Files with identical size and hash, likely redundant"
    }
}

# ── Diagnostic mode: test environment and paths ─────────────────────────

if ($Diagnostic) {
    Write-Host "`n=== DISK CLEANER DIAGNOSTICS ===" -ForegroundColor Cyan
    Write-Host "Time: $(Get-Date)" -ForegroundColor Gray

    # Test environment variables
    Write-Host "`nEnvironment Variables:" -ForegroundColor Yellow
    @("TEMP", "LOCALAPPDATA", "APPDATA", "USERPROFILE") | ForEach-Object {
        $val = [Environment]::GetEnvironmentVariable($_)
        if ($val) {
            Write-DiagSuccess "$_ = $val"
        } else {
            Write-DiagError "$_ is not set"
        }
    }

    # Test each category's paths
    Write-Host "`nCategory Paths:" -ForegroundColor Yellow
    $allCats = [ordered]@{}
    foreach ($key in $categoriesDef.Keys) {
        $allCats[$key] = $categoriesDef[$key]
    }
    foreach ($catId in $allCats.Keys) {
        $catDef = $allCats[$catId]
        Write-Host "`n[$catId] $($catDef.Label)" -ForegroundColor White

        foreach ($pathSpec in $catDef.Paths) {
            $resolvedPath = $null
            if ($pathSpec.Fixed) {
                $resolvedPath = $pathSpec.Fixed
            } elseif ($pathSpec.Env) {
                $base = [Environment]::GetEnvironmentVariable($pathSpec.Env)
                if ($base) {
                    if ($pathSpec.Suffix) {
                        $resolvedPath = Join-Path $base $pathSpec.Suffix
                    } else {
                        $resolvedPath = $base
                    }
                }
            }

            if ($resolvedPath) {
                if (Test-Path $resolvedPath -ErrorAction SilentlyContinue) {
                    Write-DiagSuccess "Path exists: $resolvedPath"
                    $size = (Get-ChildItem -Path $resolvedPath -Recurse -File -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum -ErrorAction SilentlyContinue).Sum
                    if ($size) {
                        Write-Diag "  Size: $(Format-FileSize $size)"
                    }
                } else {
                    Write-DiagWarning "Path not found: $resolvedPath"
                }
            } else {
                Write-DiagError "Could not resolve path for env=$($pathSpec.Env) suffix=$($pathSpec.Suffix)"
            }
        }
    }

    Write-Host "`n=== END DIAGNOSTICS ===" -ForegroundColor Cyan
    return
}

# ── List categories mode ───────────────────────────────────────────────

if ($ListCategories) {
    $allCats = [ordered]@{}
    foreach ($key in $categoriesDef.Keys) { $allCats[$key] = $categoriesDef[$key] }
    foreach ($k in $deepCategoriesDef.Keys) { $allCats[$k] = $deepCategoriesDef[$k] }
    foreach ($k in $allCats.Keys) {
        $c = $allCats[$k]
        $risk = if ($c.Risk) { $c.Risk } else { "review" }
        $label = if ($c.Label) { $c.Label } else { $k }
        $desc = if ($c.Desc) { $c.Desc } else { "" }
        $localLabel = Get-DisplayName $k
        if ($localLabel -ne $k) { $label = "$localLabel ($label)" }
        Write-Output ("  {0,-24s} [{1,-8s}]  {2} - {3}" -f $k, $risk, $label, $desc)
    }
    return
}

# ── Resolve path spec ──────────────────────────────────────────────────

function Resolve-PathSpec($spec) {
    if ($spec.Fixed) { return $spec.Fixed }
    if ($spec.Env) {
        $base = [Environment]::GetEnvironmentVariable($spec.Env)
        if (-not $base) {
            Write-DiagWarning "Environment variable $($spec.Env) is not set"
            return $null
        }
        if ($spec.Suffix) { return Join-Path $base $spec.Suffix }
        return $base
    }
    return $null
}

# ── Scan logic ─────────────────────────────────────────────────────────

$report = @{
    scan_time = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    mode      = if ($Deep) { "deep" } else { "quick" }
    categories = [ordered]@{}
    summary   = @{}
    errors    = @()
}

$allCats = [ordered]@{}
foreach ($key in $categoriesDef.Keys) { $allCats[$key] = $categoriesDef[$key] }
if ($Deep) {
    foreach ($k in $deepCategoriesDef.Keys) { $allCats[$k] = $deepCategoriesDef[$k] }
}
if ($Categories) {
    $filterList = $Categories.Split(",") | ForEach-Object { $_.Trim() }
    $filtered = [ordered]@{}
    foreach ($k in $filterList) {
        if ($allCats.Contains($k)) { $filtered[$k] = $allCats[$k] }
    }
    $allCats = $filtered
}

[long]$totalCleanable = 0
$safeList = [System.Collections.ArrayList]::new()
$moderateList = [System.Collections.ArrayList]::new()
$reviewList = [System.Collections.ArrayList]::new()
$catIndex = 0
$catTotal = $allCats.Count

Write-Diag "Starting scan of $catTotal categories..."

foreach ($catId in $allCats.Keys) {
    $catIndex++
    $catDef = $allCats[$catId]
    $label = $catDef.Label
    $risk = if ($catDef.Risk) { $catDef.Risk } else { "review" }
    $localLabel = Get-DisplayName $catId
    $displayName = if ($localLabel -ne $catId) { $localLabel } else { $label }

    Write-Progress -Activity "Scanning disk" -Status "[$catIndex/$catTotal] $displayName" -PercentComplete (($catIndex / $catTotal) * 100)
    Write-Diag "[$catIndex/$catTotal] Scanning $displayName..."

    if ($catId -eq "large_files") {
        $userprofile = $env:USERPROFILE
        $minBytes = [long]($catDef.MinSizeMB) * 1MB
        $largeItems = [System.Collections.ArrayList]::new()
        $skipPatterns = @("\AppData\","\.git\","\node_modules\","\.venv\")
        try {
            Get-ChildItem -Path $userprofile -Recurse -File -ErrorAction SilentlyContinue |
                Where-Object {
                    $_.Length -ge $minBytes -and (
                        $_.FullName -notmatch '\\AppData\\' -and
                        $_.FullName -notmatch '\\\.git\\' -and
                        $_.FullName -notmatch '\\node_modules\\'
                    )
                } |
                Select-Object -First 200 |
                ForEach-Object {
                    [void]$largeItems.Add(@{
                        Path = $_.FullName; Size = $_.Length
                        SizeHuman = Format-FileSize $_.Length
                        Modified = $_.LastWriteTime.ToString("yyyy-MM-dd")
                    })
                }
        } catch {
            $report.errors += "Error scanning for large files: $($_.Exception.Message)"
        }
        $largeItems = @($largeItems | Sort-Object { $_.Size } -Descending | Select-Object -First $Top)
        $catTotalSize = 0
        if ($largeItems.Count -gt 0) {
            foreach ($item in $largeItems) {
                $catTotalSize += $item.Size
            }
        }
        $catResult = @{
            label = $label; display_name = $displayName; risk = $risk; description = $catDef.Desc
            total_size = $catTotalSize; file_count = $largeItems.Count
            items = $largeItems
        }
    }
    elseif ($catId -eq "duplicates") {
        $userprofile = $env:USERPROFILE
        $sizeMap = @{}
        $count = 0
        Write-Progress -Activity "Scanning duplicates" -Status "Collecting file sizes..." -PercentComplete 0
        try {
            Get-ChildItem -Path $userprofile -Recurse -File -ErrorAction SilentlyContinue |
                Where-Object { $_.Length -gt 1MB -and $_.FullName -notmatch '\\AppData\\' } |
                ForEach-Object {
                    if (-not $sizeMap.ContainsKey($_.Length)) { $sizeMap[$_.Length] = [System.Collections.ArrayList]::new() }
                    [void]$sizeMap[$_.Length].Add($_.FullName)
                    $count++
                    if ($count % 5000 -eq 0) {
                        Write-Progress -Activity "Scanning duplicates" -Status "Collected $count files..." -PercentComplete 50
                    }
                }
        } catch {
            $report.errors += "Error scanning for duplicates: $($_.Exception.Message)"
        }
        $dupGroups = [System.Collections.ArrayList]::new()
        $hashCount = 0
        $candidates = @($sizeMap.Keys | Where-Object { $sizeMap[$_].Count -ge 2 })
        foreach ($sz in $candidates) {
            $paths = $sizeMap[$sz]
            $hashCount++
            Write-Progress -Activity "Hashing duplicates" -Status "Group $hashCount of $($candidates.Count)" -PercentComplete (($hashCount / $candidates.Count) * 100)
            $hashMap = @{}
            foreach ($p in $paths) {
                try {
                    $stream = [System.IO.File]::OpenRead($p)
                    $md5 = [System.Security.Cryptography.MD5]::Create()
                    $hash = [BitConverter]::ToString($md5.ComputeHash($stream)).Replace("-","")
                    $stream.Close()
                    if (-not $hashMap.ContainsKey($hash)) { $hashMap[$hash] = [System.Collections.ArrayList]::new() }
                    [void]$hashMap[$hash].Add($p)
                } catch {}
            }
            foreach ($h in @($hashMap.Keys)) {
                $dupes = $hashMap[$h]
                if ($dupes.Count -ge 2) {
                    $wasted = [long]$sz * ($dupes.Count - 1)
                    [void]$dupGroups.Add(@{
                        size = $sz; wasted = $wasted
                        wastedHuman = Format-FileSize $wasted
                        count = $dupes.Count; sizeEach = Format-FileSize $sz
                        files = @($dupes | Select-Object -First 5)
                    })
                }
            }
        }
        $dupGroups = @($dupGroups | Sort-Object { $_.wasted } -Descending | Select-Object -First $Top)
        $catTotalSize = 0
        if ($dupGroups.Count -gt 0) {
            foreach ($g in $dupGroups) {
                $catTotalSize += $g.wasted
            }
        }
        $fileCount = 0
        foreach ($g in $dupGroups) { $fileCount += ($g.count - 1) }
        $catResult = @{
            label = $label; display_name = $displayName; risk = $risk; description = $catDef.Desc
            total_size = $catTotalSize; file_count = $fileCount
            items = $dupGroups
        }
    }
    else {
        $catFiles = [System.Collections.ArrayList]::new()
        $ageDays = if ($catDef.AgeDays) { $catDef.AgeDays } else { 0 }
        $ageCutoff = if ($ageDays -gt 0) { (Get-Date).AddDays(-$ageDays) } else { $null }
        $filter = if ($catDef.Filter) { $catDef.Filter } else { "" }

        foreach ($pathSpec in $catDef.Paths) {
            $resolvedPath = Resolve-PathSpec $pathSpec
            if (-not $resolvedPath) {
                $report.errors += "Could not resolve path for $catId"
                continue
            }
            if (-not (Test-Path $resolvedPath -ErrorAction SilentlyContinue)) {
                Write-DiagWarning "Path not found: $resolvedPath"
                continue
            }

            Write-Diag "  Scanning: $resolvedPath"
            $files = Get-FilesInDirectory -Dir $resolvedPath -Pattern $filter
            Write-Diag "  Found $($files.Count) files"

            foreach ($f in $files) {
                if ($ageCutoff -and $f.MTime -gt $ageCutoff) { continue }
                [void]$catFiles.Add(@{
                    Path = $f.Path; Size = $f.Size
                    SizeHuman = Format-FileSize $f.Size
                    Modified = if ($f.MTime) { $f.MTime.ToString("yyyy-MM-dd") } else { "unknown" }
                })
            }
        }
        $catFiles = @($catFiles | Sort-Object { $_.Size } -Descending | Select-Object -First $Top)
        $catTotalSize = 0
        if ($catFiles.Count -gt 0) {
            foreach ($f in $catFiles) {
                $catTotalSize += $f.Size
            }
        }
        $catResult = @{
            label = $label; display_name = $displayName; risk = $risk; description = $catDef.Desc
            total_size = $catTotalSize; file_count = $catFiles.Count
            items = $catFiles
        }
    }

    $totalCleanable += $catResult.total_size
    if ($catResult.file_count -gt 0) {
        $report.categories[$catId] = $catResult
        switch ($risk) {
            "safe"     { [void]$safeList.Add($catId) }
            "moderate" { [void]$moderateList.Add($catId) }
            default    { [void]$reviewList.Add($catId) }
        }
        Write-DiagSuccess "  $displayName : $($catResult.file_count) files, $(Format-FileSize $catResult.total_size)"
    } else {
        Write-DiagWarning "  $displayName : No files found"
    }
}

Write-Progress -Activity "Scanning disk" -Completed

$report.summary = @{
    total_cleanable = $totalCleanable
    total_cleanable_human = Format-FileSize $totalCleanable
    category_count = $report.categories.Count
    categories_by_risk = @{
        safe     = @($safeList)
        moderate = @($moderateList)
        review   = @($reviewList)
    }
}

Write-Diag "`nScan complete. Found $($report.categories.Count) categories with files, total: $(Format-FileSize $totalCleanable)"

# ── Cleanup mode ───────────────────────────────────────────────────────

if ($Cleanup -or $DryRun) {
    $cleanupResult = @{
        action = if ($DryRun) { "dry_run" } else { "cleanup" }
        timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
        categories_processed = @()
        files_deleted = 0
        files_failed = 0
        space_freed = 0
        errors = @()
        details = @{}
    }

    $catsToClean = @()
    if ($Categories) {
        $catsToClean = $Categories.Split(",") | ForEach-Object { $_.Trim() }
    } else {
        # Default: only clean safe categories
        $catsToClean = @($report.categories.Keys | Where-Object { $report.categories[$_].risk -eq "safe" })
    }

    $cleanIndex = 0
    $cleanTotal = $catsToClean.Count

    foreach ($catId in $catsToClean) {
        $cleanIndex++
        if (-not $report.categories.Contains($catId)) { continue }
        $catData = $report.categories[$catId]
        $catRisk = $catData.risk

        # Never auto-clean review-tier items
        if ($catRisk -eq "review" -and -not $Force) {
            $cleanupResult.errors += "Skipped '$catId' (review tier requires -Force flag)"
            continue
        }

        # Moderate items need -Force or confirmation
        if ($catRisk -eq "moderate" -and -not $Force -and -not $DryRun) {
            Write-Host ""
            Write-Host "WARNING: '$($catData.display_name)' is moderate-risk." -ForegroundColor Yellow
            $confirm = Read-Host "Type 'yes' to confirm cleanup of this category"
            if ($confirm -ne "yes") {
                $cleanupResult.errors += "Skipped '$catId' (user declined)"
                continue
            }
        }

        Write-Progress -Activity "Cleaning" -Status "[$cleanIndex/$cleanTotal] $($catData.display_name)" -PercentComplete (($cleanIndex / $cleanTotal) * 100)

        $deleted = 0
        $failed = 0
        $freed = 0

        if ($catData.items) {
            foreach ($item in $catData.items) {
                $fpath = $item.Path
                $fsize = $item.Size
                if (-not $fpath) { continue }
                if ($DryRun) {
                    $deleted++
                    $freed += $fsize
                } else {
                    try {
                        if (Test-Path $fpath) {
                            Remove-Item -LiteralPath $fpath -Force -Recurse -ErrorAction Stop
                            $deleted++
                            $freed += $fsize
                        }
                    } catch {
                        $failed++
                        $cleanupResult.errors += "Failed to delete: $fpath - $($_.Exception.Message)"
                    }
                }
            }
        }

        $cleanupResult.details[$catId] = @{
            label = $catData.display_name; risk = $catRisk
            files_deleted = $deleted; files_failed = $failed
            space_freed = $freed; space_freed_human = Format-FileSize $freed
        }
        $cleanupResult.files_deleted += $deleted
        $cleanupResult.files_failed += $failed
        $cleanupResult.space_freed += $freed
    }

    Write-Progress -Activity "Cleaning" -Completed

    $cleanupResult.space_freed_human = Format-FileSize $cleanupResult.space_freed
    $cleanupResult | ConvertTo-Json -Depth 10
    return
}

# ── Default: output scan report ────────────────────────────────────────

$report | ConvertTo-Json -Depth 10
