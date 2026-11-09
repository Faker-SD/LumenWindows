# Publishes a Vesper release that every copy of Vesper offers to install.
# Usage: tool\release.ps1 -Notes "What changed, in a sentence or two."
#
# Builds the Windows installer and the Android APK from the committed code,
# checks the APK carries Vesper's release key, and publishes both with
# latest.json to the public releases repo. See docs/RUNBOOK.md, Releases.
param(
  [Parameter(Mandatory)][string]$Notes,
  [string]$Repo = 'Anarr9/vesper-releases',
  [switch]$Skipbuild
)

$ErrorActionPreference = 'Stop'
$project = Split-Path -Parent $PSScriptRoot
Push-Location $project
try {
  $version = (Select-String -Path pubspec.yaml -Pattern '^version:\s*([0-9.]+)').Matches[0].Groups[1].Value
  $tag = "v$version"
  if (git status --porcelain) { throw 'Commit everything first, so the release is exactly what is in git.' }
  if (-not (Test-Path android\vesper-release.jks) -or -not (Test-Path android\key.properties)) { throw 'The Android release key is missing. See docs/TV.md, Signing.' }
  $env:GH_TOKEN = (gh auth token --user Anarr9)
  $ErrorActionPreference = 'Continue'
  gh release view $tag -R $Repo *> $null
  if ($LASTEXITCODE -eq 0) { throw "$tag is already published. Raise the version in pubspec.yaml and settings_data.dart." }

  if (-not $Skipbuild) {
    & (Join-Path $project 'windows\installer\build-installer.ps1')
    if ($LASTEXITCODE -ne 0 -and $LASTEXITCODE -ne $null) { throw 'The Windows build failed.' }
    . (Join-Path $PSScriptRoot 'tmdb-define.ps1')
    flutter build apk --release --no-tree-shake-icons @TmdbDefine 2>&1 | ForEach-Object { "$_" }
    if ($LASTEXITCODE -ne 0) { throw 'The Android build failed.' }
  }
  $ErrorActionPreference = 'Stop'

  # Only an APK with Vesper's own key may go out, or no update would install over it.
  $sdk = @($env:ANDROID_HOME, 'D:\Android\Sdk', "$env:LOCALAPPDATA\Android\Sdk") | Where-Object { $_ -and (Test-Path "$_\build-tools") } | Select-Object -First 1
  $signer = Get-ChildItem "$sdk\build-tools" | Sort-Object Name | Select-Object -Last 1
  $apk = 'build\app\outputs\flutter-apk\app-release.apk'
  $certs = & "$($signer.FullName)\apksigner.bat" verify --print-certs $apk 2>&1 | Out-String
  if ($certs -notmatch '26858d2895ac1b10e7a891ff4ef07de72c3c8041c7a4311c18b9d1eab053f1eb') { throw 'The APK is not signed with the Vesper release key.' }

  $out = Join-Path $project 'build\release'
  if (Test-Path $out) { Remove-Item -Recurse -Force $out }
  New-Item -ItemType Directory $out | Out-Null
  Copy-Item "build\installer\Vesper-Setup-$version.exe" "$out\Vesper-Setup.exe"
  Copy-Item $apk "$out\Vesper.apk"
  $base = "https://github.com/$Repo/releases/download/$tag"
  function Entry($name) {
    $f = Get-Item "$out\$name"
    [ordered]@{ url = "$base/$name"; sha256 = (Get-FileHash $f.FullName -Algorithm SHA256).Hash.ToLower(); size = $f.Length }
  }
  $feed = [ordered]@{ version = $version; notes = $Notes; windows = (Entry 'Vesper-Setup.exe'); android = (Entry 'Vesper.apk') }
  [IO.File]::WriteAllText("$out\latest.json", ($feed | ConvertTo-Json -Depth 4), (New-Object Text.UTF8Encoding $false))

  gh release create $tag -R $Repo --title "Vesper $version" --notes $Notes "$out\Vesper-Setup.exe" "$out\Vesper.apk" "$out\latest.json"
  if ($LASTEXITCODE -ne 0) { throw 'Publishing failed.' }
  "Published Vesper $version. Every copy will offer it the next time it looks."
} finally {
  Pop-Location
}
