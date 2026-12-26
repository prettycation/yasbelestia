param(
    [ValidateSet('Inventory','Theme','Install','Terminal','Library')][string]$Mode = 'Inventory',
    [string]$Packages
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)

function Read-Json($Path) {
    if (Test-Path -LiteralPath $Path -PathType Leaf) {
        Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json
    }
}
function Scoop-Roots {
    $configHome = if ($env:XDG_CONFIG_HOME) { $env:XDG_CONFIG_HOME } else { Join-Path $HOME '.config' }
    $config = Read-Json (Join-Path $configHome 'scoop/config.json')
    $shim = Get-Command scoop -ErrorAction SilentlyContinue | Select-Object -First 1
    $fromShim = if ($shim -and $shim.Source -and (Split-Path (Split-Path $shim.Source) -Leaf) -eq 'shims') {
        Split-Path (Split-Path $shim.Source)
    }
    $userRoot = @($env:SCOOP, $config.root_path, $fromShim, (Join-Path $HOME 'scoop')) |
        Where-Object { $_ } | Select-Object -First 1
    $globalRoot = @($env:SCOOP_GLOBAL, $config.global_path, (Join-Path $env:ProgramData 'scoop')) |
        Where-Object { $_ } | Select-Object -First 1
    @(@{root=$userRoot; global=$false}, @{root=$globalRoot; global=$true})
}
function Get-ScoopApps {
    $roots = @(Scoop-Roots)
    $bucketIndexes = @{}
    # An ARP entry whose executable/installer lives under Scoop belongs to that app even if its display name differs.
    $uninstall = @(Get-ItemProperty -Path @(
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
    ) -ErrorAction SilentlyContinue)
    foreach ($scope in $roots) {
        $appsPath = Join-Path $scope.root 'apps'
        if (!(Test-Path -LiteralPath $appsPath)) { continue }
        foreach ($app in Get-ChildItem -LiteralPath $appsPath -Directory) {
            $current = Join-Path $app.FullName 'current'
            if (!(Test-Path -LiteralPath $current) -and (Get-Command scoop -ErrorAction SilentlyContinue)) {
                # Scoop's no_junction configuration uses the actual version directory.
                $prefix = & scoop prefix $app.Name 2>$null | Select-Object -Last 1
                if ($prefix -and ([string]$prefix).StartsWith($app.FullName + '\', [StringComparison]::OrdinalIgnoreCase)) {
                    $current = [string]$prefix
                }
            }
            # Current Scoop releases use the scoop- prefixed names; older installations do not.
            $installed = Read-Json (Join-Path $current 'scoop-install.json')
            if (!$installed) { $installed = Read-Json (Join-Path $current 'install.json') }
            $manifest = Read-Json (Join-Path $current 'scoop-manifest.json')
            if (!$manifest) { $manifest = Read-Json (Join-Path $current 'manifest.json') }
            if (!$installed -or !$manifest -or $app.Name -eq 'scoop') { continue }
            $bucket = [string]$installed.bucket
            $latest = $null
            if ($bucket -match '^[\w.-]+$') {
                $bucketPath = Join-Path $roots[0].root "buckets/$bucket"
                if (Test-Path -LiteralPath $bucketPath) {
                    if (!$bucketIndexes.ContainsKey($bucket)) {
                        $index = @{}
                        $manifestDir = Join-Path $bucketPath 'bucket'
                        if (!(Test-Path -LiteralPath $manifestDir)) { $manifestDir = $bucketPath }
                        foreach ($file in Get-ChildItem -LiteralPath $manifestDir -Recurse -File -Filter '*.json' |
                            Where-Object { $_.FullName -notmatch '[\\/]\.git[\\/]' }) {
                            $index[$file.BaseName] = @($index[$file.BaseName]) + @($file.FullName) | Where-Object { $_ }
                        }
                        $bucketIndexes[$bucket] = $index
                    }
                    $candidates = @($bucketIndexes[$bucket][$app.Name] | Where-Object { $_ })
                    if ($candidates.Count -eq 1) { $latest = Read-Json $candidates[0] }
                }
            }
            $aliases = @($app.Name, $manifest.name, $app.Name.Split('.')[-1])
            foreach ($shortcut in $manifest.shortcuts) {
                if ($shortcut -is [array] -and $shortcut.Count -ge 2) { $aliases += [string]$shortcut[1] }
            }
            # Include architecture-specific shortcut names and any explicit WinGet package identity.
            foreach ($arch in $manifest.architecture.PSObject.Properties) {
                foreach ($shortcut in $arch.Value.shortcuts) {
                    if ($shortcut -is [array] -and $shortcut.Count -ge 2) { $aliases += [string]$shortcut[1] }
                }
            }
            $aliases += @($manifest.winget, $manifest.winget_id)
            $appPath = $app.FullName.TrimEnd('\') + '\'
            foreach ($entry in $uninstall) {
                $paths = @($entry.InstallLocation, $entry.DisplayIcon, $entry.UninstallString, $entry.QuietUninstallString)
                if ($paths | Where-Object { $_ -and ([Environment]::ExpandEnvironmentVariables([string]$_)).IndexOf($appPath, [StringComparison]::OrdinalIgnoreCase) -ge 0 }) {
                    $aliases += @($entry.DisplayName, $entry.WinGetPackageIdentifier)
                }
            }
            [pscustomobject]@{
                id = $app.Name; bucket = $bucket; global = $scope.global
                admin = [bool]($scope.global -or $bucket -eq 'noportable' -or $manifest.admin -eq $true -or $latest.admin -eq $true)
                known = [bool]$latest; held = [bool]($installed.hold -eq $true); aliases = @($aliases | Where-Object { $_ -is [string] -and $_ } | Select-Object -Unique)
            }
        }
    }
}

# WinGet's private tracking index records installer operations, unlike winget list's ARP correlation.
# Read it without modifying it or requiring an extra SQLite executable/module.
function Get-WingetTracked {
    $state = Join-Path $env:LOCALAPPDATA 'Packages/Microsoft.DesktopAppInstaller_8wekyb3d8bbwe/LocalState'
    if (!('YasbelestiaTracking' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
public static class YasbelestiaTracking {
    [DllImport("winsqlite3.dll", CallingConvention=CallingConvention.Cdecl)] static extern int sqlite3_open_v2(byte[] path, out IntPtr db, int flags, IntPtr vfs);
    [DllImport("winsqlite3.dll", CallingConvention=CallingConvention.Cdecl)] static extern int sqlite3_close(IntPtr db);
    [DllImport("winsqlite3.dll", CallingConvention=CallingConvention.Cdecl)] static extern int sqlite3_busy_timeout(IntPtr db, int ms);
    [DllImport("winsqlite3.dll", CallingConvention=CallingConvention.Cdecl)] static extern int sqlite3_prepare_v2(IntPtr db, byte[] sql, int n, out IntPtr stmt, IntPtr tail);
    [DllImport("winsqlite3.dll", CallingConvention=CallingConvention.Cdecl)] static extern int sqlite3_step(IntPtr stmt);
    [DllImport("winsqlite3.dll", CallingConvention=CallingConvention.Cdecl)] static extern IntPtr sqlite3_column_text(IntPtr stmt, int column);
    [DllImport("winsqlite3.dll", CallingConvention=CallingConvention.Cdecl)] static extern int sqlite3_column_bytes(IntPtr stmt, int column);
    [DllImport("winsqlite3.dll", CallingConvention=CallingConvention.Cdecl)] static extern int sqlite3_finalize(IntPtr stmt);
    static byte[] Utf8(string s) { return Encoding.UTF8.GetBytes(s + "\0"); }
    static string Read(IntPtr stmt, int column) {
        IntPtr p = sqlite3_column_text(stmt, column);
        byte[] bytes = new byte[sqlite3_column_bytes(stmt, column)];
        if (p != IntPtr.Zero) Marshal.Copy(p, bytes, 0, bytes.Length);
        return Encoding.UTF8.GetString(bytes);
    }
    public static string[] Records(string path) {
        IntPtr db = IntPtr.Zero, stmt = IntPtr.Zero;
        var result = new List<string>();
        try {
            if (sqlite3_open_v2(Utf8(path), out db, 1, IntPtr.Zero) != 0) throw new Exception("Cannot open tracking catalog");
            sqlite3_busy_timeout(db, 2000);
            if (sqlite3_prepare_v2(db, Utf8("SELECT ids.id, versions.version FROM manifest JOIN ids ON manifest.id=ids.rowid JOIN versions ON manifest.version=versions.rowid"), -1, out stmt, IntPtr.Zero) != 0)
                throw new Exception("Unsupported WinGet tracking schema");
            int status;
            while ((status = sqlite3_step(stmt)) == 100) result.Add(Read(stmt, 0) + "\t" + Read(stmt, 1));
            if (status != 101) throw new Exception("Cannot read tracking catalog");
            return result.ToArray();
        } finally {
            if (stmt != IntPtr.Zero) sqlite3_finalize(stmt);
            if (db != IntPtr.Zero) sqlite3_close(db);
        }
    }
}
'@
    }
    if (!(Test-Path -LiteralPath $state)) { return }
    foreach ($folder in Get-ChildItem -LiteralPath $state -Directory) {
        $db = Join-Path $folder.FullName 'installed.db'
        if (!(Test-Path -LiteralPath $db -PathType Leaf)) { continue }
        foreach ($record in [YasbelestiaTracking]::Records($db)) {
            $id, $version = $record -split "`t", 2
            [pscustomobject]@{ id = $id; version = $version }
        }
    }
}
function Get-Inventory {
    $scoop = @(Get-ScoopApps)
    $tracked = @()
    $trackingError = ''
    try { $tracked = @(Get-WingetTracked) } catch { $trackingError = $_.Exception.Message }
    @{ scoop = $scoop; tracked = $tracked; trackingError = $trackingError }
}

function Normalize-Name([string]$Name) {
    ($Name.ToLowerInvariant() -replace '[^a-z0-9\u0080-\uffff]', '')
}

function Test-WingetOwner($Inventory, [string]$Id, [string]$Version, [string]$Name) {
    if ($Inventory.trackingError) { return $false }
    if (!($Inventory.tracked | Where-Object { $_.id -eq $Id -and $_.version -eq $Version })) { return $false }
    $names = @($Id, $Id.Split('.')[-1], $Name) | ForEach-Object { Normalize-Name $_ }
    foreach ($app in $Inventory.scoop) {
        foreach ($alias in $app.aliases) {
            $key = Normalize-Name $alias
            if ($key -and $key -in $names) { return $false }
        }
    }
    return $true
}

function Invoke-ScoopUpdate($App) {
    $arguments = @('update', $App.id)
    if ($App.global) { $arguments += '--global' }
    if ($App.admin) {
        if (!(Get-Command sudo -ErrorAction SilentlyContinue)) {
            Write-Warning 'sudo is unavailable; administrator update skipped.'
            return
        }
        & sudo scoop @arguments
    } else { & scoop @arguments }
}

switch ($Mode) {
    'Inventory' { Get-Inventory | ConvertTo-Json -Depth 8 -Compress }
    'Theme' {
        $local = Read-Json (Join-Path $PSScriptRoot '../../manifest.json')
        $remote = Invoke-RestMethod 'https://raw.githubusercontent.com/prettycation/yasbelestia/HEAD/manifest.json' -TimeoutSec 30
        @{ available = ($remote.id -eq 'prettycation.yasbelestia' -and $remote.type -eq 'config' -and
            ($remote.version -is [int] -or $remote.version -is [long]) -and $remote.version -gt $local.version); version = $remote.version } | ConvertTo-Json -Compress
    }
    'Install' {
        # Only validated ids, versions and names from the UI are passed as a base64 JSON argument.
        if ($Packages -notmatch '^[A-Za-z0-9+/=]+$') { throw 'Invalid package selection' }
        $arg = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Mode Terminal -Packages $Packages"
        $p = Start-Process powershell.exe -ArgumentList $arg -Wait -PassThru
        exit $p.ExitCode
    }
    'Terminal' {
        $selection = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($Packages)) | ConvertFrom-Json
        $inventory = Get-Inventory
        try {
            foreach ($package in @($selection)) {
                if ($package.id -notmatch '^[A-Za-z0-9][A-Za-z0-9._+-]*$') { throw 'Invalid package id' }
                Write-Host ">> Updating $($package.id)" -ForegroundColor Cyan
                if ($package.source -eq 'scoop') {
                    $matches = @($inventory.scoop | Where-Object id -eq $package.id)
                    if ($matches.Count -ne 1 -or !$matches[0].known) {
                        Write-Warning 'Cannot unambiguously resolve the current bucket manifest; skipped.'
                        continue
                    }
                    $app = $matches[0]
                    if ($app.held) { Write-Warning "Scoop app is held; skipped."; continue }
                    Invoke-ScoopUpdate $app
                    if ($LASTEXITCODE -ne 0) { Write-Warning "Scoop returned $LASTEXITCODE" }
                } elseif ($package.source -eq 'winget' -and (Test-WingetOwner $inventory $package.id $package.installedVersion $package.name)) {
                    & winget upgrade --id $package.id --exact --accept-source-agreements --accept-package-agreements --disable-interactivity
                    if ($LASTEXITCODE -ne 0) { Write-Warning "WinGet returned $LASTEXITCODE" }
                } else { Write-Warning 'No confirmed ownership; skipped.' }
            }
        } finally { Read-Host 'Done. Press Enter to close' | Out-Null }
    }
}
