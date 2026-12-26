# Downloads the theme's fonts from Google's repositories and installs them in Windows for this user, without
# administrator rights. The welcome guide runs it on the first start and after each update. Fonts already installed are
# skipped; prints the files that went in, as JSON.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
Add-Type -AssemblyName System.Drawing
Add-Type @"
using System; using System.Runtime.InteropServices;
public static class FontApi {
    [DllImport("gdi32.dll", CharSet = CharSet.Unicode)] public static extern int AddFontResource(string file);
    [DllImport("user32.dll")] public static extern IntPtr SendMessageTimeout(IntPtr h, uint m, UIntPtr w, IntPtr l, uint f, uint t, out UIntPtr r);
}
"@
# Pinned to a commit and checked against its SHA-256, so the file is always the one tested
$fonts = @(
    @{ Family = 'Rubik'; File = 'Rubik-VariableFont_wght.ttf'
       Url = 'https://raw.githubusercontent.com/google/fonts/e09ebe46ba39be6077deb3fe9a866fce278bb9f8/ofl/rubik/Rubik%5Bwght%5D.ttf'
       Hash = '1B3A7437BA2AF80E465E773ED60C5036D1BA6ACE492D89046DBCF18FB31E4E88' },
    @{ Family = 'Material Symbols Rounded'; File = 'MaterialSymbolsRounded.ttf'
       Url = 'https://raw.githubusercontent.com/google/material-design-icons/10ecc14790612ca8fd164e3f4ffe9c16fc50d5b7/variablefont/MaterialSymbolsRounded%5BFILL,GRAD,opsz,wght%5D.ttf'
       Hash = '7E74E36533CCEE12C2B81E75BFCF3CCF123D3BB7E7E46D65D94445F23DB0C97C' }
)
$installed = (New-Object System.Drawing.Text.InstalledFontCollection).Families.Name
$target = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Fonts'
$key = 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Fonts'
New-Item $target -ItemType Directory -Force | Out-Null
$added = @()
foreach ($font in $fonts) {
    if ($installed -contains $font.Family) { continue }
    $download = Join-Path $env:TEMP $font.File
    try {
        Invoke-WebRequest $font.Url -OutFile $download -UseBasicParsing
    } catch {
        # The raw-content CDN occasionally returns 503. Ask GitHub's contents API for
        # exactly the same pinned blob instead; its bytes must pass the same hash below.
        $uri = [Uri]$font.Url
        $parts = $uri.AbsolutePath.TrimStart('/').Split('/', 4)
        $api = "https://api.github.com/repos/$($parts[0])/$($parts[1])/contents/$($parts[3])?ref=$($parts[2])"
        Invoke-WebRequest $api -Headers @{
            Accept = 'application/vnd.github.raw+json'
            'User-Agent' = 'yasbelestia-font-installer'
        } -OutFile $download -UseBasicParsing
    }
    if ((Get-FileHash $download -Algorithm SHA256).Hash -ne $font.Hash) {
        Remove-Item $download
        throw "$($font.File) isn't the expected file"
    }
    $path = Join-Path $target $font.File
    Move-Item $download $path -Force
    New-ItemProperty $key -Name "$($font.Family) (TrueType)" -Value $path -PropertyType String -Force | Out-Null
    if ([FontApi]::AddFontResource($path) -eq 0) { throw "Windows didn't take $($font.File)" }
    $added += $path
}
# Tells open apps the fonts changed (WM_FONTCHANGE to every window)
$result = [UIntPtr]::Zero
[void][FontApi]::SendMessageTimeout([IntPtr]0xffff, 0x1D, [UIntPtr]::Zero, [IntPtr]::Zero, 2, 5000, [ref]$result)
ConvertTo-Json -Compress -InputObject @($added)
