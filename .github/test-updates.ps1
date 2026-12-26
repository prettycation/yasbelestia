$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$script = Join-Path $PSScriptRoot '../widgets/FrameUtilities/updates.ps1'
. $script -Mode Library
function Assert($Condition, $Description) {
    if (!$Condition) { throw "FAIL: $Description" }
    Write-Host "PASS: $Description"
}
$fixture = Join-Path $env:RUNNER_TEMP 'update-fixture'
$env:SCOOP = Join-Path $fixture 'scoop'
$env:SCOOP_GLOBAL = Join-Path $fixture 'global'
$env:XDG_CONFIG_HOME = Join-Path $fixture 'config'
function Add-Fixture($Id, $Bucket, $InstalledAdmin, $LatestAdmin, $Global = $false, $Held = $false) {
    $root = if ($Global) { $env:SCOOP_GLOBAL } else { $env:SCOOP }
    $app = Join-Path $root "apps/$Id/current"
    $bucketPath = Join-Path $env:SCOOP "buckets/$Bucket/bucket/a"
    New-Item -ItemType Directory -Force $app, $bucketPath | Out-Null
    @{bucket=$Bucket;hold=$Held} | ConvertTo-Json | Set-Content "$app/install.json"
    @{version='1';admin=$InstalledAdmin;shortcuts=@(,@('sample.exe','Example Alias'))} | ConvertTo-Json -Depth 5 | Set-Content "$app/manifest.json"
    @{version='2';admin=$LatestAdmin} | ConvertTo-Json | Set-Content "$bucketPath/$Id.json"
}
Add-Fixture 'ordinary' 'main' $false $false
Add-Fixture 'publisher.adminapp' 'margin' $false $true
Add-Fixture 'oldadmin' 'abyss' $true $false
Add-Fixture 'nonportable' 'noportable' $false $false
Add-Fixture 'globalapp' 'main' $false $false $true
Add-Fixture 'heldapp' 'main' $false $false $false $true
# Modern Scoop metadata names must also work.
Rename-Item (Join-Path $env:SCOOP 'apps/publisher.adminapp/current/install.json') 'scoop-install.json'
Rename-Item (Join-Path $env:SCOOP 'apps/publisher.adminapp/current/manifest.json') 'scoop-manifest.json'
$apps = @(Get-ScoopApps)
Assert ($apps.Count -eq 6) 'all installed Scoop apps, including those held and not outdated'
foreach ($id in 'publisher.adminapp','oldadmin','nonportable','globalapp') {
    Assert (($apps | Where-Object id -eq $id).admin) "elevation: $id"
}
Assert (-not ($apps | Where-Object id -eq 'ordinary').admin) 'normal Scoop app is not elevated'
Assert (($apps | Where-Object id -eq 'heldapp').held) 'held flag retained'
# Exercise actual Windows SQLite reader against a tracking-index fixture.
$db = Join-Path $fixture 'installed.db'
@'
import sqlite3, sys
with sqlite3.connect(sys.argv[1]) as db:
    db.executescript("""
    CREATE TABLE ids(id TEXT);
    CREATE TABLE versions(version TEXT);
    CREATE TABLE manifest(id INTEGER, version INTEGER);
    INSERT INTO ids VALUES ('Vendor.Ordinary'), ('Publisher.AdminApp'), ('Vendor.WingetOnly'), ('Vendor.HeldApp'), ('Vendor.DifferentIdentifier');
    INSERT INTO versions VALUES ('1'), ('2');
    INSERT INTO manifest VALUES (1, 1), (2, 1), (3, 2), (4, 1), (5, 1);
    """)
'@ | python - $db
if ($LASTEXITCODE -ne 0) { throw 'SQLite fixture initialization failed' }
# Initialize the same native reader without relying on the machine's existing database.
try { Get-WingetTracked | Out-Null } catch { Write-Host "Existing tracking catalog: $_" }
$records = @([YasbelestiaTracking]::Records($db) | ForEach-Object {
    $id, $version = $_ -split "`t", 2
    [pscustomobject]@{id=$id;version=$version}
})
Assert ($records.Count -eq 5) 'native winsqlite3 tracking reader'
$inventory = @{scoop=$apps;tracked=$records;trackingError=''}
Assert (Test-WingetOwner $inventory 'Vendor.WingetOnly' '2' 'WinGet Only') 'explicitly tracked version is eligible'
Assert (-not (Test-WingetOwner $inventory 'Vendor.WingetOnly' '1' 'WinGet Only')) 'version mismatch excluded'
Assert (-not (Test-WingetOwner $inventory 'Vendor.Manual' '1' 'Manual app')) 'untracked manual install excluded'
Assert (-not (Test-WingetOwner $inventory 'Vendor.Ordinary' '1' 'Ordinary')) 'Scoop priority on duplicate'
Assert (-not (Test-WingetOwner $inventory 'Publisher.AdminApp' '1' 'Other')) 'Scoop fully qualified name priority'
Assert (-not (Test-WingetOwner $inventory 'Vendor.HeldApp' '1' 'Held App')) 'held Scoop app still has priority'
Assert (-not (Test-WingetOwner $inventory 'Vendor.DifferentIdentifier' '1' 'Example Alias')) 'shortcut alias dedup'
$inventory.trackingError = 'unreadable'
Assert (-not (Test-WingetOwner $inventory 'Vendor.WingetOnly' '2' 'WinGet Only')) 'fail closed if tracking schema unavailable'
# Capture the commands without running installers or accepting UAC in a headless session.
function sudo { $script:invocations += "sudo $args" }
function scoop { $script:invocations += "scoop $args" }
$script:invocations = @()
foreach ($id in 'ordinary','publisher.adminapp','oldadmin','nonportable','globalapp') {
    Invoke-ScoopUpdate ($apps | Where-Object id -eq $id)
}
Assert (($invocations -join ';') -eq 'scoop update ordinary;sudo scoop update publisher.adminapp;sudo scoop update oldadmin;sudo scoop update nonportable;sudo scoop update globalapp --global') 'per-package sudo dispatch'
Remove-Item Function:sudo, Function:scoop
# Identity and URL are checked against source; no destructive theme installation in CI.
$manifest = Get-Content (Join-Path $PSScriptRoot '../manifest.json') -Raw | ConvertFrom-Json
Assert ($manifest.id -eq 'prettycation.yasbelestia' -and $manifest.version -ge 5) 'fork identity and version'
$qml = Get-Content (Join-Path $PSScriptRoot '../widgets/FrameUtilities/FrameUtilities.qml') -Raw
Assert ($qml -match 'windowsUpdate: false' -and $qml -notmatch 'restartRequired|updates\.install\("windows"') 'Windows Update disabled'
Assert ($qml -match 'yasbc addons install https://github.com/prettycation/yasbelestia') 'fork-only update command'
