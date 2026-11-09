# Fetches the Samsung TV emulator packages and everything they depend on from
# Samsung's TV extension server, checks each SHA-256, and places their files in
# the SDK. Install scripts are kept aside to read, not run: they write the
# machine-wide registry, which needs admin.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$base = 'https://download.tizen.org/sdk/extensions/tv_extensions'
$list = Get-Content D:\tizen-dl\tv_pkg_list.txt -Raw
$blocks = @{}
foreach ($b in ($list -split "(?:\r?\n){2,}")) {
  $m = [regex]::Match($b, '(?m)^Package : (.+?)\s*$')
  if ($m.Success) { $blocks[$m.Groups[1].Value] = $b }
}
$todo = New-Object System.Collections.Generic.Queue[string]
$todo.Enqueue('TV-SAMSUNG-Public-Emulator')
$seen = @{}
$root = 'D:\tizen-dl\tvemu'
New-Item -ItemType Directory -Force $root | Out-Null
while ($todo.Count) {
  $n = $todo.Dequeue()
  if ($seen[$n]) { continue }
  $seen[$n] = $true
  $b = $blocks[$n]
  if (-not $b) { "skip $n (not on the TV server)"; continue }
  $deps = [regex]::Match($b, '(?m)^Install-dependency : (.+)$').Groups[1].Value
  foreach ($d in ($deps -split ',')) { $d = ($d -replace '\[.*?\]', '').Trim(); if ($d) { $todo.Enqueue($d) } }
  $path = [regex]::Match($b, '(?m)^Path : (.+?)\s*$').Groups[1].Value
  $sha = [regex]::Match($b, '(?m)^SHA256 : (.+?)\s*$').Groups[1].Value
  if (-not $path) { continue }
  $zip = Join-Path $root "$n.zip"
  Invoke-WebRequest "$base$path" -UseBasicParsing -OutFile $zip
  $ok = (Get-FileHash $zip).Hash.ToLower() -eq $sha.ToLower()
  if (-not $ok) { "BAD CHECKSUM $n, not used"; continue }
  $x = Join-Path $root $n
  Expand-Archive $zip $x -Force
  if (Test-Path "$x\data") { Copy-Item "$x\data\*" D:\tizen-sdk\ -Recurse -Force }
  $scripts = Get-ChildItem $x -File | Where-Object { $_.Name -match '^(install|remove)' } | ForEach-Object Name
  "ok $n $([math]::Round((Get-Item $zip).Length / 1MB, 1)) MB scripts: $($scripts -join ',')"
  Remove-Item $zip
}
