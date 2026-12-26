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
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$env:YASB_CONFIG_HOME\widgets\FrameWelcome\install-fonts.ps1"
        if ($LASTEXITCODE -eq 0) { break }
        if ($attempt -eq 3) { throw 'Font setup failed after three attempts' }
        Start-Sleep -Seconds (5 * $attempt)
    }
    $settingsDir = Join-Path $env:LOCALAPPDATA 'YASB\data\ashbornxs.yasbelestia\FrameWelcome'
    New-Item -ItemType Directory -Force $settingsDir | Out-Null
    @{ seenVersion = 4; hideTaskbar = $false; virtualDesktops = $true; workspaceIcons = $true } | ConvertTo-Json | Set-Content "$settingsDir\settings.json" -Encoding utf8
    $wmConfig = Join-Path $env:RUNNER_TEMP 'glazewm-test.yaml'
    $env:GLAZEWM_CONFIG_PATH = $wmConfig
    @'
general:
  startup_commands: []
  shutdown_commands: []
  cursor_jump:
    enabled: false
workspaces:
  - name: '1'
    bind_to_monitor: 0
    keep_alive: true
  - name: '2'
    bind_to_monitor: 0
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
    $controlPath = Join-Path $env:YASB_CONFIG_HOME 'widgets\FrameGlazeWMControl\FrameGlazeWMControl.qml'
    $controlQml = Get-Content $controlPath -Raw
    $controlProbe = @'
    Timer {
        interval: 500
        running: true
        repeat: true
        property int phase: 0
        property string targetDirection: ""
        onTriggered: {
            let workspacePhase = 0
            try { workspacePhase = JSON.parse(FileStore.read("windows-smoke.json")).phase } catch (e) {}
            if (phase === 0 && workspacePhase === 2 && control.running && control.visible
                && control.version !== "" && control.paused === false && control.direction !== "") {
                targetDirection = control.direction === "horizontal" ? "vertical" : "horizontal"
                control.invoke(["command", "set-tiling-direction", targetDirection])
                phase = 1
            } else if (phase === 1 && control.direction === targetDirection && !command.running && !control.problem) {
                control.invoke(["command", "wm-toggle-pause"])
                phase = 2
            } else if (phase === 2 && control.paused === true && !command.running && !control.problem) {
                control.invoke(["command", "wm-toggle-pause"])
                phase = 3
            } else if (phase === 3 && control.paused === false && !command.running && !control.problem) {
                control.invoke(["command", "wm-reload-config"])
                phase = 4
            } else if (phase === 4 && !command.running && !control.problem) {
                phase = 5
            } else if (phase === 5 && FileStore.exists("control-exit")) {
                control.invoke(["command", "wm-exit"])
                phase = 6
            } else if (phase === 6 && !control.running && !command.running && FileStore.exists("control-start")) {
                control.startManager()
                phase = 7
            } else if (phase === 7 && control.running && !command.running && !control.problem) {
                phase = 8
            }
            FileStore.write("control-smoke.json", JSON.stringify({
                phase: phase, direction: control.direction, targetDirection: targetDirection,
                running: control.running, paused: control.paused, version: control.version,
                visible: control.visible, problem: control.problem
            }))
        }
    }
'@
    $controlQml.Insert($controlQml.LastIndexOf('}'), "`n$controlProbe`n") | Set-Content $controlPath -Encoding utf8
    $utilitiesPath = Join-Path $env:YASB_CONFIG_HOME 'widgets\FrameUtilities\FrameUtilities.qml'
    $utilitiesQml = Get-Content $utilitiesPath -Raw
    # Only the test copy gets a fixed long update model, after the other runtime checks finish.
    $utilitiesQml = $utilitiesQml.Replace(
        'readonly property var packageUpdates: inventory ? updates.updates.filter(update => managedUpdate(update)) : []',
        'readonly property var packageUpdates: scrollTest ? Array.from({length: 12}, (_, i) => ({source: "winget", id: "Test.Package" + i, name: "Test package " + (i + 1), installedVersion: "1", availableVersion: "2"})) : (inventory ? updates.updates.filter(update => managedUpdate(update)) : [])')
    $utilitiesProbe = @'
    property bool scrollTest: false
    Timer {
        interval: 500
        running: true
        repeat: true
        property bool scrolled: false
        onTriggered: {
            FileStore.write("updates-smoke.json", JSON.stringify({
                windowsDisabled: !updates.windowsUpdate,
                dataPath: ThemeSettings.dataFolder.file("settings.json"),
                inventoryReady: !!utilities.inventory,
                inventoryError: inventoryCheck.error,
                scriptPath: utilities.updateScript
            }))
            if (!FileStore.exists("updates-scroll-start"))
                return
            if (!utilities.scrollTest) {
                utilities.scrollTest = true
                updatesColumn.open = true
                drawer.open(true)
                return
            }
            if (!scrolled && packageRepeater.count === 12 && updateList.contentHeight > updateList.height
                    && updateList.height > 0) {
                updateList.flick(0, -3000)
                scrolled = true
            }
            const last = packageRepeater.itemAt(packageRepeater.count - 1)
            const lastBottom = last ? last.mapToItem(updateList, 0, last.height).y : -1
            FileStore.write("updates-scroll.json", JSON.stringify({
                count: packageRepeater.count, height: updateList.height, contentHeight: updateList.contentHeight,
                contentY: updateList.contentY, lastBottom: lastBottom, moving: updateList.moving,
                scrollbarSize: updateScrollbar.size, allVisible: updateAllButton.visible, allLabel: allLabel.text
            }))
        }
    }
'@
    $utilitiesQml.Insert($utilitiesQml.LastIndexOf('}'), "`n$utilitiesProbe`n") | Set-Content $utilitiesPath -Encoding utf8
    # Start the actual window manager, ensure its IPC endpoint answers, then run YASB.
    & $wmcli start --config $wmConfig
    if ($LASTEXITCODE -ne 0) { throw "GlazeWM start failed" }
    Wait-For 'GlazeWM IPC' { (Test-NetConnection 127.0.0.1 -Port 6123 -WarningAction SilentlyContinue).TcpTestSucceeded } 60
    $workspaces = & $wmcli query workspaces | Out-String
    Write-Host $workspaces
    if ($LASTEXITCODE -ne 0) { throw 'GlazeWM IPC query failed' }
    $wmState = $workspaces | ConvertFrom-Json
    if (!$wmState.success -or @($wmState.data.workspaces).Count -lt 2) { throw 'GlazeWM test fixture did not activate both workspaces' }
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
    Wait-For 'control panel changes split direction, pauses, resumes and reloads GlazeWM' {
        $p = Get-Content "$env:YASB_CONFIG_HOME\control-smoke.json" -Raw | ConvertFrom-Json
        $p.phase -eq 5 -and $p.running -and !$p.paused -and !$p.problem
    } 90
    Copy-Item "$env:YASB_CONFIG_HOME\control-smoke.json" "$evidence\control-actions.json"
    New-Item "$env:YASB_CONFIG_HOME\control-exit" -ItemType File | Out-Null
    Wait-For 'control panel exits GlazeWM and YASB disconnects' {
        $p = Read-Probe
        $p.phase -eq 3 -and !$p.connected -and !$p.tiling
    } 60
    Read-Probe | ConvertTo-Json -Depth 12 | Tee-Object -FilePath "$evidence\disconnected.json"
    New-Item "$env:YASB_CONFIG_HOME\control-start" -ItemType File | Out-Null
    Wait-For 'GlazeWM reconnects without restarting YASB' {
        $p = Read-Probe
        $p.phase -eq 4 -and $p.connected -and $p.count -ge 2 -and $p.visible
    } 90
    Read-Probe | ConvertTo-Json -Depth 12 | Tee-Object -FilePath "$evidence\reconnected.json"
    Wait-For 'control panel starts GlazeWM again' { (Get-Content "$env:YASB_CONFIG_HOME\control-smoke.json" -Raw | ConvertFrom-Json).phase -eq 8 } 60
    Copy-Item "$env:YASB_CONFIG_HOME\control-smoke.json" "$evidence\control-reconnected.json"
    Wait-For 'update panel loads, disables Windows Update, and preserves the data namespace' {
        $p = Get-Content "$env:YASB_CONFIG_HOME\updates-smoke.json" -Raw | ConvertFrom-Json
        $p.windowsDisabled -and $p.inventoryReady -and !$p.inventoryError -and
            $p.dataPath -match 'ashbornxs\.yasbelestia[\\/]FrameWelcome[\\/]settings\.json$' -and (Test-Path $p.scriptPath)
    } 90
    Copy-Item "$env:YASB_CONFIG_HOME\updates-smoke.json" "$evidence\updates-smoke.json"
    New-Item "$env:YASB_CONFIG_HOME\updates-scroll-start" -ItemType File | Out-Null
    Wait-For 'all twelve updates are reachable by scrolling while Update all remains visible' {
        $p = Get-Content "$env:YASB_CONFIG_HOME\updates-scroll.json" -Raw | ConvertFrom-Json
        $p.count -eq 12 -and $p.height -gt 0 -and $p.contentHeight -gt $p.height -and
            $p.scrollbarSize -lt 1 -and $p.contentY -gt 0 -and !$p.moving -and
            $p.lastBottom -le ($p.height + 2) -and $p.lastBottom -gt 0 -and $p.allVisible -and $p.allLabel -match '12'
    } 60
    Copy-Item "$env:YASB_CONFIG_HOME\updates-scroll.json" "$evidence\updates-scroll.json"
    if ($yasbProcess.HasExited) { throw 'YASB process exited' }
    $log = Get-Content "$env:YASB_CONFIG_HOME\yasb.log" -Raw
    if ($log -match 'Some widgets have errors|could not load.*using the built-in bar|uses the default theme, its theme could not load|Error loading config|Traceback \(most recent call last\)') {
        throw 'YASB logged a theme/widget load failure'
    }
    $workspaceErrors = Select-String -Path "$env:YASB_CONFIG_HOME\yasb.log" -Pattern '(?:FrameGlazeWM(?:Control)?|FrameUtilities)\.qml.*(Error:|is not a type|Cannot assign|is not defined|Type .* unavailable)'
    if ($workspaceErrors) { $workspaceErrors | Out-Host; throw 'FrameGlazeWM emitted QML errors' }
    Write-Host 'PASS: real YASB 3.0 and GlazeWM integration'
} finally {
    Get-ChildItem $env:YASB_CONFIG_HOME -Filter 'yasb.log*' -ErrorAction SilentlyContinue | Copy-Item -Destination $evidence -Force
    foreach ($probeFile in @("windows-smoke.json", "control-smoke.json", "updates-smoke.json", "updates-scroll.json")) {
        if (Test-Path "$env:YASB_CONFIG_HOME\$probeFile") { Copy-Item "$env:YASB_CONFIG_HOME\$probeFile" $evidence -Force }
    }
    Get-ChildItem $evidence -Filter 'yasb.log*' | ForEach-Object { Get-Content $_.FullName -Tail 80 | Out-Host }
    if ($yasbc -and (Test-Path $yasbc)) { & $yasbc stop 2>$null }
    if ($wmcli -and (Test-Path $wmcli)) { & $wmcli command wm-exit 2>$null }
}
