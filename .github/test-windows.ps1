$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$evidence = Join-Path $env:RUNNER_TEMP 'yasbelestia-evidence'
$env:YASB_CONFIG_HOME = Join-Path $env:RUNNER_TEMP 'yasbelestia-config'
New-Item -ItemType Directory -Force $evidence, $env:YASB_CONFIG_HOME | Out-Null
function Install-ReleaseMsi($repo, $tag, $asset) {
    $release = Invoke-RestMethod "https://api.github.com/repos/$repo/releases/tags/$tag" -Headers @{ Authorization = "Bearer $env:GH_TOKEN"; 'User-Agent' = 'yasbelestia-ci' }
    $file = $release.assets | Where-Object name -eq $asset | Select-Object -First 1
    if (!$file) { throw "Missing $asset in $repo / $tag" }
    Write-Host "Installing $($release.name) [$($release.target_commitish)]"
    $msi = Join-Path $env:RUNNER_TEMP $asset
    Invoke-WebRequest $file.browser_download_url -OutFile $msi
    $hash = (Get-FileHash $msi -Algorithm SHA256).Hash.ToLowerInvariant()
    if (!$file.digest -or $file.digest -ne "sha256:$hash") { throw "SHA256 mismatch for $asset" }
    $log = Join-Path $evidence "$asset.log"
    $p = Start-Process msiexec.exe -ArgumentList "/i `"$msi`" /qn /norestart /l*v `"$log`"" -Wait -PassThru
    if ($p.ExitCode -notin 0,3010) { throw "$asset installation failed ($($p.ExitCode))" }
}
function Wait-For($description, [scriptblock]$condition, [int]$seconds = 60) {
    $deadline = (Get-Date).AddSeconds($seconds)
    do {
        try { if (& $condition) { Write-Host "PASS: $description"; return } }
        catch { Write-Verbose "$_" }
        Start-Sleep -Milliseconds 500
    } while ((Get-Date) -lt $deadline)
    throw "Timed out: $description"
}
function Read-Probe {
    Get-Content (Join-Path $env:YASB_CONFIG_HOME 'windows-smoke.json') -Raw | ConvertFrom-Json
}
function Get-BarCount {
    [BarCheck]::Count()
}
Add-Type @'
using System;
using System.Runtime.InteropServices;
using System.Text;
public static class BarCheck {
    private delegate bool EnumProc(IntPtr hwnd, IntPtr arg);
    [DllImport("user32.dll")] private static extern bool EnumWindows(EnumProc proc, IntPtr arg);
    [DllImport("user32.dll")] private static extern bool IsWindowVisible(IntPtr hwnd);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] private static extern int GetWindowText(IntPtr hwnd, StringBuilder text, int max);
    public static int Count() {
        int count = 0;
        EnumWindows((hwnd, arg) => {
            var title = new StringBuilder(256);
            GetWindowText(hwnd, title, title.Capacity);
            if (IsWindowVisible(hwnd) && title.ToString() == "YasbBar") count++;
            return true;
        }, IntPtr.Zero);
        return count;
    }
}
'@
try {
    Install-ReleaseMsi 'amnweb/yasb' 'dev' 'yasb-dev-x64.msi'
    Install-ReleaseMsi 'glzr-io/glazewm' 'v3.10.1' 'standalone-glazewm-v3.10.1-x64.msi'
    $yasb = Join-Path $env:ProgramFiles 'YASB\yasb.exe'
    $yasbc = Join-Path $env:ProgramFiles 'YASB\yasbc.exe'
    $wm = Join-Path $env:ProgramFiles 'glzr.io\GlazeWM\glazewm.exe'
    $wmcli = Join-Path $env:ProgramFiles 'glzr.io\GlazeWM\cli\glazewm.exe'
    foreach ($exe in @($yasb,$yasbc,$wm,$wmcli)) {
        if (!(Test-Path $exe)) { throw "Executable missing: $exe" }
    }
    $version = & $yasbc --version | Out-String
    Write-Host $version
    if ($version -notmatch 'v3\.0\.\d+') { throw 'Expected YASB 3.0' }
    & $wmcli --version
    # Copy the real theme, not a minimal stand-in.
    Copy-Item config.yaml, manifest.json, changelog.json, layouts, matugen, themes, widgets -Destination $env:YASB_CONFIG_HOME -Recurse -Force
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$env:YASB_CONFIG_HOME\widgets\FrameWelcome\install-fonts.ps1"
    if ($LASTEXITCODE -ne 0) { throw 'Font setup failed' }
    $settingsDir = Join-Path $env:LOCALAPPDATA 'YASB\data\ashbornxs.yasbelestia\FrameWelcome'
    New-Item -ItemType Directory -Force $settingsDir | Out-Null
    @{ seenVersion = 4; hideTaskbar = $false; virtualDesktops = $true; workspaceIcons = $true } | ConvertTo-Json | Set-Content "$settingsDir\settings.json" -Encoding utf8
    $wmConfig = Join-Path $env:RUNNER_TEMP 'glazewm-test.yaml'
    @'
general:
  startup_commands: []
  shutdown_commands: []
  cursor_jump:
    enabled: false
workspaces:
  - name: '1'
    keep_alive: true
  - name: '2'
    keep_alive: true
window_rules:
  - commands: ['ignore']
    match:
      - window_process: { equals: 'yasb' }
'@ | Set-Content $wmConfig -Encoding utf8
    # Only the test copy gains an observer. It exercises the production switchTo()
    # and reads GlazeWM's real model, not the optimistic activeIndex animation.
    $qmlPath = Join-Path $env:YASB_CONFIG_HOME 'widgets\FrameGlazeWM\FrameGlazeWM.qml'
    $qml = Get-Content $qmlPath -Raw
    $probe = @'
    Timer {
        interval: 500
        running: true
        repeat: true
        property int phase: 0
        onTriggered: {
            const active = glazewm.workspaces.find(w => w.displayed)
            const target = root.workspaces.find(w => w.id === "2")
            if (phase === 0 && glazewm.connected && active?.name === "1" && target && root.visible) {
                root.switchTo(target.index)
                phase = 1
            } else if (phase === 1 && glazewm.connected && active?.name === "2") {
                phase = 2
            } else if (phase === 2 && !glazewm.connected) {
                phase = 3
            } else if (phase === 3 && glazewm.connected && glazewm.workspaces.length >= 2) {
                phase = 4
            }
            FileStore.write("windows-smoke.json", JSON.stringify({
                phase: phase, tiling: root.tiling, connected: glazewm.connected,
                shown: root.shown, visible: root.visible, count: glazewm.workspaces.length,
                active: active?.name ?? "", workspaces: root.workspaces
            }))
        }
    }
'@
    $end = $qml.LastIndexOf('}')
    $qml.Insert($end, "`n$probe`n") | Set-Content $qmlPath -Encoding utf8
    # Start the actual window manager, ensure its IPC endpoint answers, then run YASB.
    $wmProcess = Start-Process $wm -ArgumentList "start --config `"$wmConfig`"" -PassThru
    Wait-For 'GlazeWM IPC' { (Test-NetConnection 127.0.0.1 -Port 6123 -WarningAction SilentlyContinue).TcpTestSucceeded } 60
    $workspaces = & $wmcli query workspaces | Out-String
    Write-Host $workspaces
    if ($LASTEXITCODE -ne 0) { throw 'GlazeWM IPC query failed' }
    & $wmcli command focus --workspace 1
    if ($LASTEXITCODE -ne 0) { throw 'Could not focus workspace 1' }
    $yasbProcess = Start-Process $yasb -PassThru
    Wait-For 'four visible YASB frame windows' { (Get-BarCount) -ge 4 } 90
    Wait-For 'GlazeWM model loaded and theme switchTo(2) confirmed by actual workspace event' {
        $p = Read-Probe
        $p.phase -eq 2 -and $p.connected -and $p.visible -and $p.count -ge 2 -and $p.active -eq '2'
    } 90
    Read-Probe | ConvertTo-Json -Depth 12 | Tee-Object -FilePath "$evidence\connected.json"
    & $wmcli query workspaces | Tee-Object -FilePath "$evidence\glazewm-workspaces.json"
    if ($LASTEXITCODE -ne 0) { throw 'GlazeWM IPC lost' }
    & $wmcli command wm-exit
    if ($LASTEXITCODE -ne 0) { throw 'GlazeWM shutdown command failed' }
    Wait-For 'GlazeWM disconnected and YASB falls back to native desktops' {
        $p = Read-Probe
        $p.phase -eq 3 -and !$p.connected -and !$p.tiling -and $p.shown
    } 60
    Read-Probe | ConvertTo-Json -Depth 12 | Tee-Object -FilePath "$evidence\disconnected.json"
    $wmProcess = Start-Process $wm -ArgumentList "start --config `"$wmConfig`"" -PassThru
    Wait-For 'GlazeWM reconnects without restarting YASB' {
        $p = Read-Probe
        $p.phase -eq 4 -and $p.connected -and $p.count -ge 2 -and $p.visible
    } 90
    Read-Probe | ConvertTo-Json -Depth 12 | Tee-Object -FilePath "$evidence\reconnected.json"
    if ($yasbProcess.HasExited) { throw 'YASB process exited' }
    $log = Get-Content "$env:YASB_CONFIG_HOME\yasb.log" -Raw
    if ($log -match 'Some widgets have errors|could not load.*using the built-in bar|uses the default theme, its theme could not load|Error loading config|Traceback \(most recent call last\)') {
        throw 'YASB logged a theme/widget load failure'
    }
    $workspaceErrors = Select-String -Path "$env:YASB_CONFIG_HOME\yasb.log" -Pattern 'FrameGlazeWM.qml.*(Error:|is not a type|Cannot assign|is not defined|Type .* unavailable)'
    if ($workspaceErrors) { $workspaceErrors | Out-Host; throw 'FrameGlazeWM emitted QML errors' }
    Write-Host 'PASS: real YASB 3.0 and GlazeWM integration'
} finally {
    Get-ChildItem $env:YASB_CONFIG_HOME -Filter 'yasb.log*' -ErrorAction SilentlyContinue | Copy-Item -Destination $evidence -Force
    if (Test-Path "$env:YASB_CONFIG_HOME\windows-smoke.json") { Copy-Item "$env:YASB_CONFIG_HOME\windows-smoke.json" $evidence -Force }
    Get-ChildItem $evidence -Filter 'yasb.log*' | ForEach-Object { Get-Content $_.FullName -Tail 80 | Out-Host }
    if ($yasbc -and (Test-Path $yasbc)) { & $yasbc stop 2>$null }
    if ($wmcli -and (Test-Path $wmcli)) { & $wmcli command wm-exit 2>$null }
}
