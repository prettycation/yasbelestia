# Colours YASB, tacky-borders and enabled GlazeWM native borders from the current Windows wallpaper with matugen.
# FrameWallpaperSync runs it when the wallpaper changes, and the guide's settings when a new Material You
# scheme or mode is picked; each passes -Scheme and -Mode, which the theme's settings keep.
# FrameWallpapers passes -Image, the picked wallpaper's preview, to recolour at once instead of waiting the ~6 s
# Wallpaper Engine takes to update Windows' wallpaper (which then recolours again from the real picture).
param([string]$Scheme = 'scheme-smart', [string]$Mode = 'dark', [string]$Image)

$s = $Scheme
$m = $Mode

$wallpaper = if ($Image) { $Image } else { (Get-ItemProperty 'HKCU:\Control Panel\Desktop').WallPaper }
if (-not $wallpaper) { Write-Error 'No wallpaper set'; exit 1 }

# matugen from the PATH, or where `cargo install matugen` puts it
$matugen = (Get-Command matugen -ErrorAction SilentlyContinue).Source
if (-not $matugen) { $matugen = Join-Path $env:USERPROFILE '.cargo\bin\matugen.exe' }
# config.toml names YASB's config folder {yasb}; matugen gets a copy with the real folder
$yasb = if ($env:YASB_CONFIG_HOME) { $env:YASB_CONFIG_HOME } else { Join-Path $env:USERPROFILE '.config\yasb' }
$config = Join-Path $env:TEMP 'yasbelestia-matugen.toml'
[IO.File]::WriteAllText($config, [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'config.toml')).Replace('{yasb}', $yasb.Replace('\', '/')))
& $matugen image $wallpaper -c $config -m $m -t $s --source-color-index 0
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

# tacky-borders: only its colour lines are rewritten, and it reloads the file by itself (watch_config_changes)
$tackyConfig = Join-Path $env:USERPROFILE '.config\tacky-borders\config.yaml'
$tackyColors = Join-Path $PSScriptRoot 'tacky-colors.txt'
if ((Test-Path -LiteralPath $tackyConfig) -and (Test-Path -LiteralPath $tackyColors)) {
    $c = @{}
    Get-Content -LiteralPath $tackyColors | ForEach-Object { $k, $v = $_ -split '=', 2; if ($v) { $c[$k.Trim()] = $v.Trim() } }
    $old = [IO.File]::ReadAllText($tackyConfig)
    $new = $old -replace '(?m)(^  active_color:\s*\r?\n\s*colors: )\[[^\]]*\]', "`${1}[`"$($c.active)`", `"$($c.active)`"]"
    $new = $new -replace '(?m)(^  inactive_color:\s*\r?\n\s*colors: )\[[^\]]*\]', "`${1}[`"$($c.inactive)`", `"$($c.inactive)`"]"
    $new = $new -replace '(stack_color: )"[^"]*"', "`${1}`"$($c.stack)`""
    $new = $new -replace '(monocle_color: )"[^"]*"', "`${1}`"$($c.monocle)`""
    $new = $new -replace '(floating_color: )"[^"]*"', "`${1}`"$($c.floating)`""
    if ($new -ne $old) { [IO.File]::WriteAllText($tackyConfig, $new) }
}

# GlazeWM: update only existing enabled native border colours in its normal block-style YAML.
# Preserve indentation, quoting, comments, disabled borders and all other window effects.
$glazeConfig = if ($env:GLAZEWM_CONFIG_PATH) { $env:GLAZEWM_CONFIG_PATH } else { Join-Path $env:USERPROFILE '.glzr/glazewm/config.yaml' }
if ((Test-Path -LiteralPath $glazeConfig -PathType Leaf) -and (Test-Path -LiteralPath $tackyColors)) {
    $c = @{}
    Get-Content -LiteralPath $tackyColors | ForEach-Object { $k, $v = $_ -split '=', 2; if ($v) { $c[$k.Trim()] = $v.Trim() } }
    $old = [IO.File]::ReadAllText($glazeConfig)
    $lines = [regex]::Split($old, '(?<=\n)')
    $parents = [Collections.Generic.List[object]]::new()
    $borders = @{}
    for ($i = 0; $i -lt $lines.Length; $i++) {
        if ($lines[$i] -notmatch '^(?<space> *)(?<name>[a-z_]+):(?<value>[^\r\n]*)(?:\r?\n)?$') { continue }
        $indent = $Matches.space.Length
        $name = $Matches.name
        $value = $Matches.value.Trim()
        while ($parents.Count -gt 0 -and $parents[$parents.Count - 1].indent -ge $indent) {
            $parents.RemoveAt($parents.Count - 1)
        }
        $path = (@($parents | ForEach-Object { $_.name }) + $name) -join '.'
        if ($path -match '^window_effects\.(focused_window|other_windows)\.border\.(enabled|color)$') {
            $which = $Matches[1]
            $property = $Matches[2]
            if (!$borders.ContainsKey($which)) { $borders[$which] = @{} }
            if ($property -eq 'enabled') { $borders[$which].enabled = $value -match '^true(?:\s+#.*)?$' }
            else { $borders[$which].color = $i }
        }
        if ($value -eq '' -or $value.StartsWith('#')) {
            $parents.Add(@{ indent = $indent; name = $name })
        }
    }
    foreach ($which in @('focused_window', 'other_windows')) {
        $border = $borders[$which]
        $color = if ($which -eq 'focused_window') { $c.active } else { $c.inactive }
        if (!$border -or !$border.enabled -or !$border.ContainsKey('color') -or $color -notmatch '^#[0-9a-fA-F]{6}$') { continue }
        # Only replace a quoted RGB value; YAML aliases, inline maps and other unsupported formats stay untouched.
        $i = $border.color
        $lines[$i] = $lines[$i] -replace '^([ ]*color:[ ]*)([''"])(#[0-9a-fA-F]{6})\2(?=[ \t]*(?:#|\r?$))', ('${1}${2}' + $color + '${2}')
    }
    $new = $lines -join ''
    if ($new -ne $old) {
        [IO.File]::WriteAllText($glazeConfig, $new)
        if (Get-Process glazewm -ErrorAction SilentlyContinue) {
            $glazeCli = Join-Path $env:ProgramFiles 'glzr.io/GlazeWM/cli/glazewm.exe'
            if (!(Test-Path -LiteralPath $glazeCli)) { $glazeCli = (Get-Command glazewm -ErrorAction SilentlyContinue).Source }
            if ($glazeCli) { & $glazeCli command wm-reload-config | Out-Null }
        }
    }
}

# Your own extra targets, if any: local.ps1 next to this script gets matugen, the picture and the scheme
$local = Join-Path $PSScriptRoot 'local.ps1'
if (Test-Path -LiteralPath $local) {
    & $local -Matugen $matugen -Wallpaper $wallpaper -Mode $m -Scheme $s -Preview:([bool]$Image)
}
"$s $m"
