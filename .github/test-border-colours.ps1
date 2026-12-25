$ErrorActionPreference = 'Stop'
$env:YASB_CONFIG_HOME = Join-Path $env:RUNNER_TEMP 'yasbelestia-colours'
New-Item -ItemType Directory -Force $env:YASB_CONFIG_HOME | Out-Null
Copy-Item matugen, themes -Destination $env:YASB_CONFIG_HOME -Recurse -Force
$tacky = Join-Path $env:USERPROFILE '.config\tacky-borders\config.yaml'
New-Item -ItemType Directory -Force (Split-Path $tacky) | Out-Null
@'
watch_config_changes: true
global:
  active_color:
    colors: ["#000000", "#000000"]
  inactive_color:
    colors: ["#000000", "#000000"]
  stack_color: "#000000"
  monocle_color: "#000000"
  floating_color: "#000000"
  border_width: 4
'@ | Set-Content $tacky -Encoding utf8
$env:GLAZEWM_CONFIG_PATH = Join-Path $env:RUNNER_TEMP 'native-glazewm-colours.yaml'
@'
window_effects:
  focused_window:
    border:
      enabled: true # keep
      color: '#000000' # keep
    hide_title_bar:
      enabled: false
  other_windows:
    border:
      enabled: true
      color: "#000000"
general:
  startup_commands: []
'@ | Set-Content $env:GLAZEWM_CONFIG_PATH -Encoding utf8
Add-Type -AssemblyName System.Drawing
$bmp = New-Object System.Drawing.Bitmap 64,64
$graphics = [Drawing.Graphics]::FromImage($bmp)
$graphics.Clear([Drawing.Color]::FromArgb(77, 110, 205))
$wallpaper = Join-Path $env:RUNNER_TEMP 'test-wallpaper.png'
$bmp.Save($wallpaper, [Drawing.Imaging.ImageFormat]::Png)
$graphics.Dispose()
$bmp.Dispose()
& "$env:YASB_CONFIG_HOME\matugen\apply.ps1" -Image $wallpaper -Scheme scheme-tonal-spot -Mode dark
if ($LASTEXITCODE -ne 0) { throw 'Matugen failed' }
$colours = Get-Content "$env:YASB_CONFIG_HOME\matugen\tacky-colors.txt" -Raw | ConvertFrom-StringData
$config = Get-Content $tacky -Raw
foreach ($key in 'active','inactive','stack','monocle','floating') {
    if ($colours[$key] -notmatch '^#[0-9a-fA-F]{6}$' -or !$config.Contains($colours[$key])) { throw "Colour $key was not applied" }
}
if ($config -match '#000000' -or $config -notmatch 'border_width: 4' -or $config -notmatch 'watch_config_changes: true') {
    throw 'Colour update failed to preserve non-colour settings'
}
if ((Get-Content "$env:YASB_CONFIG_HOME\themes\matugen.qml" -Raw) -notmatch [regex]::Escape($colours.active)) { throw 'YASB theme colour was not generated' }
Write-Host $config
$native = Get-Content $env:GLAZEWM_CONFIG_PATH -Raw
if (!$native.Contains("color: '$($colours.active)' # keep") -or !$native.Contains("color: `"$($colours.inactive)`"") -or
    $native -notmatch 'enabled: true # keep' -or $native -notmatch 'hide_title_bar:\s*enabled: false' -or $native -notmatch 'startup_commands: \[\]') {
    throw "GlazeWM native border rewrite failed: $native"
}
# A disabled border stays unchanged on subsequent recolours.
$native = $native.Replace('enabled: true # keep', 'enabled: false # keep').Replace("color: '$($colours.active)' # keep", "color: '#123456' # keep")
[IO.File]::WriteAllText($env:GLAZEWM_CONFIG_PATH, $native)
& "$env:YASB_CONFIG_HOME\matugen\apply.ps1" -Image $wallpaper -Scheme scheme-tonal-spot -Mode light
if ($LASTEXITCODE -ne 0) { throw 'Second matugen pass failed' }
if (!(Get-Content $env:GLAZEWM_CONFIG_PATH -Raw).Contains("color: '#123456' # keep")) { throw 'Disabled GlazeWM border was modified' }
Write-Host 'PASS: enabled native GlazeWM borders updated; disabled borders and other settings preserved'
Write-Host 'PASS: actual matugen generated matching YASB and tacky-borders colours without Komorebi'
