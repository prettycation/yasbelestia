$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$script = Join-Path $PSScriptRoot '../widgets/FrameUtilities/updates.ps1'
. $script -Mode Library

# A real WinGet install, not merely an ARP entry reported by winget list.
$winget = Get-Command winget.exe -ErrorAction SilentlyContinue
if (!$winget) {
    Install-Module Microsoft.WinGet.Client -Force -Scope CurrentUser -Repository PSGallery
    Import-Module Microsoft.WinGet.Client
    Repair-WinGetPackageManager -AllUsers
    $winget = Get-Command winget.exe -ErrorAction Stop
}
& $winget.Source --version
& $winget.Source install --id sharkdp.bat --exact --source winget --version 0.25.0 --accept-package-agreements --accept-source-agreements --disable-interactivity
if ($LASTEXITCODE -ne 0) { throw "WinGet installation failed: $LASTEXITCODE" }
$tracked = @(Get-WingetTracked)
if (!($tracked | Where-Object { $_.id -eq 'sharkdp.bat' -and $_.version -eq '0.25.0' })) {
    throw 'Real WinGet install was not recorded by the tracking reader'
}
Write-Host 'PASS: real WinGet tracking catalog'

# Fresh official Scoop install in a disposable root and a genuine bucket manifest.
$env:SCOOP = Join-Path $env:RUNNER_TEMP 'real-scoop'
$env:SCOOP_GLOBAL = Join-Path $env:RUNNER_TEMP 'real-scoop-global'
$env:XDG_CONFIG_HOME = Join-Path $env:RUNNER_TEMP 'real-scoop-config'
$installer = Join-Path $env:RUNNER_TEMP 'install-scoop.ps1'
Invoke-WebRequest https://get.scoop.sh -OutFile $installer
& $installer -RunAsAdmin -ScoopDir $env:SCOOP -ScoopGlobalDir $env:SCOOP_GLOBAL
$env:PATH = "$(Join-Path $env:SCOOP 'shims');$env:PATH"
& scoop install 7zip
if ($LASTEXITCODE -ne 0) { throw 'Scoop installation failed' }
$apps = @(Get-ScoopApps)
$app = $apps | Where-Object id -eq '7zip'
$apps | ConvertTo-Json -Depth 6 | Write-Host
if (!$app -or !$app.known -or $app.admin -or $app.bucket -ne 'main') { throw 'Real Scoop installation/bucket was not resolved correctly' }
Write-Host 'PASS: real Scoop installed manifest and bucket manifest'
