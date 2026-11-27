<#
.SYNOPSIS
  Copies every file listed in patch-files.txt into rof\ (the folder the patcher serves).

.EXAMPLE
  .\sync-patch-files.ps1           # copy changed files, show a summary
  .\sync-patch-files.ps1 -Prune    # also remove files from rof\ that are no longer in the manifest
  .\sync-patch-files.ps1 -Scan     # list client files changed since the base install that aren't in the manifest
#>
param(
    [string]$ClientDir = 'D:\AoT',
    [datetime]$BaseInstallTime = '2026-10-19 13:00',
    [switch]$Prune,
    [switch]$Scan
)

$ErrorActionPreference = 'Stop'
$root     = $PSScriptRoot
$rofDir   = Join-Path $root 'rof'
$manifest = Join-Path $root 'patch-files.txt'

# Files in rof\ that are managed by hand / by the build, never pruned.
$keep = @('delete.txt', 'ignore.txt', 'filelist_rof.yml', 'README.md')

# ---- parse manifest -------------------------------------------------
$entries = foreach ($line in Get-Content $manifest) {
    $t = $line.Trim()
    if ($t -eq '' -or $t.StartsWith('#')) { continue }
    $rel, $src = $t -split '\s*=\s*', 2
    $rel = $rel.Trim().TrimStart('\', '/') -replace '/', '\'
    if (-not $src) { $src = Join-Path $ClientDir $rel }
    [pscustomobject]@{ Rel = $rel; Src = $src.Trim() }
}

$dupes = $entries | Group-Object Rel | Where-Object Count -gt 1
if ($dupes) { throw "Duplicate entries in patch-files.txt: $($dupes.Name -join ', ')" }

# ---- scan mode ------------------------------------------------------
if ($Scan) {
    $listed = @{}; $entries | ForEach-Object { $listed[$_.Rel.ToLower()] = $true }
    $skipDirs = '\\(Logs|userdata|Screenshots|mozilla|voice|LaunchPad\.libs|tools)\\'
    $skipExt  = '.log', '.ini', '.opt', '.lnk', '.dmp', '.bak', '.yml'
    Write-Host "Client files changed after $BaseInstallTime that are NOT in the manifest:" -ForegroundColor Cyan
    Get-ChildItem $ClientDir -Recurse -File |
        Where-Object { $_.LastWriteTime -gt $BaseInstallTime -and
                       $_.FullName -notmatch $skipDirs -and
                       $_.Extension -notin $skipExt -and
                       $_.Name -notmatch '\.bak|^dpvs_mem\.bin$|^UIErrors\.txt$|^notes\.txt$' } |
        ForEach-Object {
            $rel = $_.FullName.Substring($ClientDir.TrimEnd('\').Length + 1)
            if (-not $listed.ContainsKey($rel.ToLower())) {
                '  {0,-45} {1,12:N0}  {2:yyyy-MM-dd HH:mm}' -f $rel, $_.Length, $_.LastWriteTime
            }
        }
    return
}

# ---- sync -----------------------------------------------------------
$added = @(); $updated = @(); $missing = @(); $big = @()
foreach ($e in $entries) {
    if (-not (Test-Path -LiteralPath $e.Src)) { $missing += "$($e.Rel)  (source: $($e.Src))"; continue }
    $dest = Join-Path $rofDir $e.Rel
    $srcItem = Get-Item -LiteralPath $e.Src
    if ($srcItem.Length -gt 50MB) { $big += "$($e.Rel) ($([math]::Round($srcItem.Length/1MB,1)) MB)" }

    if (Test-Path -LiteralPath $dest) {
        if ((Get-FileHash -LiteralPath $e.Src -Algorithm MD5).Hash -eq (Get-FileHash -LiteralPath $dest -Algorithm MD5).Hash) { continue }
        $updated += $e.Rel
    } else {
        $added += $e.Rel
    }
    New-Item -ItemType Directory -Force (Split-Path $dest) | Out-Null
    Copy-Item -LiteralPath $e.Src -Destination $dest -Force
}

# ---- orphans (in rof\ but not in manifest) --------------------------
$listedSet = @{}; $entries | ForEach-Object { $listedSet[$_.Rel.ToLower()] = $true }
$orphans = Get-ChildItem $rofDir -Recurse -File | ForEach-Object {
    $rel = $_.FullName.Substring($rofDir.Length + 1)
    if (-not $listedSet.ContainsKey($rel.ToLower()) -and $rel -notin $keep) { $rel }
}
if ($Prune -and $orphans) {
    foreach ($o in $orphans) { Remove-Item -LiteralPath (Join-Path $rofDir $o) -Force }
    Get-ChildItem $rofDir -Recurse -Directory | Sort-Object { $_.FullName.Length } -Descending |
        Where-Object { -not (Get-ChildItem $_.FullName -Force) } | Remove-Item -Force
}

# ---- report ---------------------------------------------------------
Write-Host ""
Write-Host "Added   ($($added.Count))"   -ForegroundColor Green;  $added   | ForEach-Object { "  + $_" }
Write-Host "Updated ($($updated.Count))" -ForegroundColor Yellow; $updated | ForEach-Object { "  ~ $_" }
if ($missing) { Write-Host "MISSING SOURCE ($($missing.Count))" -ForegroundColor Red; $missing | ForEach-Object { "  ! $_" } }
if ($orphans) {
    $verb = if ($Prune) { 'Removed from rof\' } else { 'In rof\ but not in manifest (run with -Prune to remove)' }
    Write-Host "$verb ($(@($orphans).Count))" -ForegroundColor Magenta; $orphans | ForEach-Object { "  - $_" }
    Write-Host "  Note: removing a file from rof\ does NOT delete it from players. Add it to rof\delete.txt for that." -ForegroundColor DarkGray
}
if ($big) { Write-Host "WARNING: files over 50 MB (GitHub rejects >100 MB):" -ForegroundColor Red; $big | ForEach-Object { "  $_" } }

$total = (Get-ChildItem $rofDir -Recurse -File | Measure-Object Length -Sum).Sum
Write-Host ""
Write-Host ("rof\ now holds {0} files, {1:N1} MB." -f (Get-ChildItem $rofDir -Recurse -File).Count, ($total / 1MB))
if ($added -or $updated -or ($Prune -and $orphans)) {
    Write-Host "Next: git add -A; git commit -m 'Patch: <what changed>'; git push" -ForegroundColor Cyan
} else {
    Write-Host "Nothing changed." -ForegroundColor Cyan
}
