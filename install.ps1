# Dirt Town modpack installer for Windows (PowerShell 5.1+).
#
#   irm https://raw.githubusercontent.com/kasutu/dirttown-modpack/main/install.ps1 | iex
#
# With options:
#   & ([scriptblock]::Create((irm https://raw.githubusercontent.com/kasutu/dirttown-modpack/main/install.ps1))) -Uninstall
#
# Options: -GameDir <path>  -NoStd  -Zip <local modpack zip>  -Uninstall
param(
    [string]$GameDir = "",
    [switch]$NoStd,
    [string]$Zip = "",
    [switch]$Uninstall
)
$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$Repo        = "kasutu/dirttown-modpack"
$StdUrl      = "https://github.com/SRP1612/dirttown-survey-design/releases/download/v1.2.0.0/survey_design-complete-1.2.0.0.zip"
$StdZipSha   = "55614e1be37d6028561a2e0922d93435932fd0262566cd8c36981848a14f0367"
$StdDllSha   = "f1555d5d542c65418b88c2987bc75722bbe3a55e0286b3bfab4d53ef73cbc261"
$ExePublic   = "9f02cd8c62056b51927afb3ed1f094f2ffa8d0e5589c74083d604a2231cc906c"  # public 27535554
$ExeStaging4 = "6161434fdf27273dc8df018da12a4fa0ee2c0e48658223e863aa693cc386d0c6"  # staging4 27601761
$Marker      = ".dirttown-modpack.installed"

function Say($m)  { Write-Host ">> $m" -ForegroundColor Green }
function Warn($m) { Write-Host "!! $m" -ForegroundColor Yellow }
function Die($m)  { Write-Host "xx $m" -ForegroundColor Red; throw $m }
function Sha($p)  { (Get-FileHash -Algorithm SHA256 -LiteralPath $p).Hash.ToLower() }

function Find-Game {
    $roots = @()
    foreach ($k in "HKCU:\Software\Valve\Steam", "HKLM:\SOFTWARE\WOW6432Node\Valve\Steam") {
        try {
            $v = Get-ItemProperty -Path $k -ErrorAction Stop
            if ($v.SteamPath)   { $roots += $v.SteamPath }
            if ($v.InstallPath) { $roots += $v.InstallPath }
        } catch {}
    }
    $roots += "${env:ProgramFiles(x86)}\Steam"
    foreach ($r in ($roots | Select-Object -Unique)) {
        $libs = @($r)
        $vdf = Join-Path $r "steamapps\libraryfolders.vdf"
        if (Test-Path $vdf) {
            foreach ($m in [regex]::Matches((Get-Content -Raw $vdf), '"path"\s+"([^"]+)"')) {
                $libs += ($m.Groups[1].Value -replace '\\\\', '\')
            }
        }
        foreach ($l in $libs) {
            $g = Join-Path $l "steamapps\common\Dirt Town"
            if (Test-Path (Join-Path $g "dirttown.exe")) { return $g }
        }
    }
    return $null
}

if (-not $GameDir) { $GameDir = Find-Game }
if (-not $GameDir -or -not (Test-Path (Join-Path $GameDir "dirttown.exe"))) {
    Die "Dirt Town not found. Run with -GameDir 'C:\path\to\Dirt Town'."
}
Say "Game folder: $GameDir"
if (Get-Process -Name dirttown -ErrorAction SilentlyContinue) { Die "Dirt Town is running. Close it first." }
$MarkerPath = Join-Path $GameDir $Marker

# ---------------------------------------------------------------- uninstall
if ($Uninstall) {
    if (-not (Test-Path $MarkerPath)) { Die "No modpack install record ($Marker) in the game folder." }
    $lines = Get-Content $MarkerPath
    $bk = ($lines | Where-Object { $_ -like "backup=*" } | Select-Object -First 1) -replace '^backup=', ''
    foreach ($l in ($lines | Where-Object { $_ -like "file=*" })) {
        $p = Join-Path $GameDir (($l -replace '^file=', '') -replace '/', '\')
        if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force }
    }
    foreach ($d in "dt_mods\core-optimizations", "dt_mods\asset-overlay", "dt_mods\rock-bearing", "dt_mods", "overlay") {
        $p = Join-Path $GameDir $d
        if ((Test-Path $p) -and -not (Get-ChildItem $p -Force)) { Remove-Item $p -Force }
    }
    if ($bk -and (Test-Path (Join-Path $bk "version.dll"))) {
        Copy-Item (Join-Path $bk "version.dll") (Join-Path $GameDir "version.dll") -Force
        Say "Restored your previous version.dll from $bk"
    }
    Remove-Item $MarkerPath -Force
    Say "Modpack removed."
    return
}

# ---------------------------------------------------------------- build check
$exeSha = Sha (Join-Path $GameDir "dirttown.exe")
$wantStd = -not $NoStd
if ($exeSha -eq $ExePublic) { Say "Game build: public 27535554" }
elseif ($exeSha -eq $ExeStaging4) {
    Say "Game build: staging4 27601761"
    if ($wantStd) { Warn "S&D 1.2.0.0 does not support staging4 yet; skipping it."; $wantStd = $false }
}
else { Die "Unsupported dirttown.exe build (sha256 $exeSha). Supported: public 27535554, staging4 27601761." }

$tmp = Join-Path ([IO.Path]::GetTempPath()) ("dtmodpack-" + [guid]::NewGuid())
New-Item -ItemType Directory -Path $tmp | Out-Null
try {
    # ------------------------------------------------------------ modpack
    $zipPath = Join-Path $tmp "modpack.zip"
    if ($Zip) { Copy-Item $Zip $zipPath }
    else {
        Say "Downloading the latest modpack release"
        Invoke-WebRequest -UseBasicParsing "https://github.com/$Repo/releases/latest/download/dirttown-modpack.zip" -OutFile $zipPath
        $sums = (Invoke-WebRequest -UseBasicParsing "https://github.com/$Repo/releases/latest/download/SHA256SUMS").Content
        if ($sums -is [byte[]]) { $sums = [Text.Encoding]::ASCII.GetString($sums) }
        $m = [regex]::Match($sums, '([0-9a-f]{64})\s+\*?dirttown-modpack\.zip')
        if (-not $m.Success -or (Sha $zipPath) -ne $m.Groups[1].Value) { Die "Modpack zip checksum mismatch." }
    }
    Expand-Archive -LiteralPath $zipPath -DestinationPath (Join-Path $tmp "x")
    $pack = Join-Path $tmp "x\dirttown-modpack"
    $gameSrc = Join-Path $pack "game"
    $files = @()
    foreach ($line in Get-Content (Join-Path $pack "game.sha256")) {
        if ($line -match '^([0-9a-f]{64})\s+\./(.+)$') {
            $rel = $Matches[2]
            if ((Sha (Join-Path $gameSrc ($rel -replace '/', '\'))) -ne $Matches[1]) { Die "Modpack file $rel failed its checksum." }
            $files += $rel
        }
    }
    $ourHostSha = ((Get-Content (Join-Path $pack "game.sha256")) | Where-Object { $_ -match '\./version\.dll$' }) -replace '\s.*$', ''

    # ------------------------------------------------------------ S&D
    if ($wantStd) {
        Say "Downloading Survey To Design 1.2.0.0 Complete from its official release"
        $stdZip = Join-Path $tmp "std.zip"
        Invoke-WebRequest -UseBasicParsing $StdUrl -OutFile $stdZip
        if ((Sha $stdZip) -ne $StdZipSha) { Die "S&D zip checksum mismatch." }
        Expand-Archive -LiteralPath $stdZip -DestinationPath (Join-Path $tmp "std")
        $stdDll = Get-ChildItem (Join-Path $tmp "std") -Recurse -Filter version.dll | Select-Object -First 1
        if (-not $stdDll -or (Sha $stdDll.FullName) -ne $StdDllSha) { Die "S&D version.dll checksum mismatch." }
    }

    # ------------------------------------------------------------ backup
    $bk = Join-Path $env:USERPROFILE ("DirtTown-backups\modpack-" + (Get-Date -Format "yyyyMMdd-HHmmss"))
    New-Item -ItemType Directory -Path $bk -Force | Out-Null
    $curHost = Join-Path $GameDir "version.dll"
    if ((Test-Path $curHost) -and (Sha $curHost) -ne $ourHostSha) {
        Copy-Item $curHost (Join-Path $bk "version.dll")
        Warn "Your existing version.dll (another loader or S&D edition) is backed up to $bk and replaced."
    }
    Get-ChildItem $GameDir -Filter "dt_chainload_*.dll" -ErrorAction SilentlyContinue | ForEach-Object { Copy-Item $_.FullName $bk }
    foreach ($d in "mod_configs", "overlay") {
        $p = Join-Path $GameDir $d
        if (Test-Path $p) { Copy-Item $p (Join-Path $bk $d) -Recurse }
    }
    Say "Backup: $bk"

    # ------------------------------------------------------------ install
    Copy-Item (Join-Path $gameSrc "*") $GameDir -Recurse -Force
    if ($wantStd) {
        Copy-Item $stdDll.FullName (Join-Path $GameDir "dt_chainload_survey_design.dll") -Force
        $files += "dt_chainload_survey_design.dll"
    }
    $record = @("version=" + (Get-Content (Join-Path $pack "VERSION")).Trim(), "backup=$bk") + ($files | ForEach-Object { "file=$_" })
    Set-Content -Path $MarkerPath -Value $record -Encoding ASCII

    Say ("Installed modpack " + (Get-Content (Join-Path $pack "VERSION")).Trim() + ".")
    Write-Host ""
    Write-Host "  Check after launching: dt_mod_loader.log in the game folder lists core-optimizations"
    Write-Host "  and asset-overlay as active."
    Write-Host "  Uninstall: & ([scriptblock]::Create((irm https://raw.githubusercontent.com/$Repo/main/install.ps1))) -Uninstall"
}
finally {
    Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
}
