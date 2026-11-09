# Builds the Windows installer: build\installer\Vesper-Setup-<version>.exe.
# Needs Inno Setup 6. Builds the Release app first unless told not to.
param([switch]$SkipBuild, [string]$Iscc = "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe")

$ErrorActionPreference = 'Stop'
if (-not (Test-Path $Iscc)) { $Iscc = "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe" }
if (-not (Test-Path $Iscc)) { throw 'Inno Setup 6 is not installed.' }
$project = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$version = ((Select-String -Path (Join-Path $project 'pubspec.yaml') -Pattern '^version:\s*([0-9.]+)').Matches[0].Groups[1].Value)

Push-Location $project
try {
  $ErrorActionPreference = 'Continue'
  if (-not $SkipBuild) {
    . (Join-Path $project 'tool/tmdb-define.ps1')
    flutter build windows --release --no-tree-shake-icons @TmdbDefine 2>&1 | ForEach-Object { "$_" }
    if ($LASTEXITCODE -ne 0) { throw 'The Windows build failed.' }
  }
  & (Join-Path $PSScriptRoot 'make-art.ps1') -Dir $PSScriptRoot
  & $Iscc "/DAppVersion=$version" (Join-Path $PSScriptRoot 'vesper.iss')
  if ($LASTEXITCODE -ne 0) { throw 'The installer build failed.' }
} finally {
  Pop-Location
}
