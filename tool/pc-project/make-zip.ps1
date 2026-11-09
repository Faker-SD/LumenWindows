# Makes the PC-only project zip to hand to someone, from the committed code:
# D:\Vesper\share\Vesper-PC-project.zip unless -Out says otherwise.
# It is Vesper's full source, so only for someone trusted with it. Android,
# Samsung, signing keys and the founder notes are left out.
param([string]$Out = 'D:\Vesper\share\Vesper-PC-project.zip')

$ErrorActionPreference = 'Stop'
$project = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
Push-Location $project
try {
  $readme = Join-Path $PSScriptRoot 'START-HERE.txt'
  git archive --format=zip --prefix=vesper/ "--add-file=$readme" -o $Out HEAD '--' .gitignore .metadata analysis_options.yaml pubspec.yaml pubspec.lock README.md CLAUDE.md lib test windows docs tool ':(exclude)docs/FOUNDER_NOTES.md' ':(exclude)tool/tizen'
  if ($LASTEXITCODE -ne 0) { throw 'git archive failed.' }
  "Made $Out from $(git rev-parse --short HEAD)."
} finally {
  Pop-Location
}
