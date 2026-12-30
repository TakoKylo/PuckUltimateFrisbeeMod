param(
    [Parameter(Mandatory = $true)]
    [string]$ChangeNote,

    [string]$GameBuild  = "B1692",
    [string]$SteamUser = $env:STEAM_USER,
    [string]$WorkshopId = "3832743133",
    [string]$AppId = "2994020" # Puck Steam AppID
)

$ErrorActionPreference = "Stop"

if (-not $SteamUser) {
    Write-Error "STEAM_USER environment variable is not set."
    exit 1
}

# Paths (publish.ps1 lives in PuckUltimateFrisbeeModscripts\)
$ModRoot     = (Resolve-Path "$PSScriptRoot\..").Path
$ProjectFile = Join-Path $ModRoot "PuckUltimateFrisbeeMod.csproj"
$DllName     = "PuckUltimateFrisbeeMod.dll"
$AssetsSrc   = Join-Path $ModRoot "assets"

$StagingRoot = Join-Path $ModRoot "dist\workshop_staging"
$BuildDir    = Join-Path $StagingRoot $GameBuild
$VdfPath     = Join-Path $ModRoot "dist\workshop_upload.vdf"

# 1. Locate .csproj and build Release
if (-not (Test-Path $ProjectFile)) {
    $FoundProj = Get-ChildItem -Path $ModRoot -Filter "*.csproj" -Recurse | Select-Object -First 1
    if ($FoundProj) {
        $ProjectFile = $FoundProj.FullName
    } else {
        Write-Error "Could not find a .csproj file inside: $ModRoot"
        exit 1
    }
}

Write-Host "Building $ProjectFile for Puck $GameBuild..." -ForegroundColor Cyan
dotnet build "$ProjectFile" -c Release
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

# 2. Find the freshly built Release DLL
$ProjectDir = Split-Path $ProjectFile -Parent
$BuiltDll   = Get-ChildItem -Path (Join-Path $ProjectDir "bin\Release") -Filter $DllName -Recurse |
              Sort-Object LastWriteTime -Descending |
              Select-Object -First 1

if (-not $BuiltDll) {
    Write-Error "Build succeeded, but could not find $DllName under $ProjectDir\bin\Release"
    exit 1
}

# 3. Wipe staging root cleanly, then create dist\workshop_staging\B1692\
if (Test-Path $StagingRoot) { Remove-Item $StagingRoot -Recurse -Force }
New-Item -ItemType Directory -Path $BuildDir -Force | Out-Null

# 4. Copy the CONTENTS of assets\ directly into B1692\ (no "assets" wrapper folder)
if (-not (Test-Path $AssetsSrc)) {
    Write-Error "Assets folder not found at: $AssetsSrc"
    exit 1
}

Copy-Item -Path "$AssetsSrc\*" -Destination $BuildDir -Recurse -Force

# 5. Copy the freshly built Release DLL into B1692\ last (overwrites any stale DLL)
Copy-Item -Path $BuiltDll.FullName -Destination $BuildDir -Force

# 6. Strip build/Unity clutter (remove *.manifest if native\ needs Windows manifests)
Get-ChildItem $BuildDir -Recurse -Include *.manifest, *.meta, *.DS_Store, *.pdb | Remove-Item -Force

# 7. Print top-level contents of B1692\ to verify layout
Write-Host "`nTop-level contents of $GameBuild\:" -ForegroundColor Yellow
Get-ChildItem $BuildDir | ForEach-Object {
    $suffix = if ($_.PSIsContainer) { "\" } else { "" }
    Write-Host "  $GameBuild\$($_.Name)$suffix"
}

# 8. Generate VDF pointing at $StagingRoot (preserves B1692\ at Workshop root)
$EscapedStaging = $StagingRoot.Replace('\', '\\')
$EscapedNote    = $ChangeNote.Replace('"', '\"')

$VdfContent = @"
"workshopitem"
{
    "appid"           "$AppId"
    "publishedfileid" "$WorkshopId"
    "contentfolder"   "$EscapedStaging"
    "changenote"      "$EscapedNote"
}
"@

Set-Content -Path $VdfPath -Value $VdfContent -Encoding UTF8

# 9. Upload via SteamCMD
Write-Host "`nUploading $GameBuild to Steam Workshop (ID: $WorkshopId)..." -ForegroundColor Cyan
steamcmd +login $SteamUser +workshop_build_item "$VdfPath" +quit