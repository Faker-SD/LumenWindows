# Sets $TmdbDefine, the build setting that gives Vesper its built-in TMDB key
# for Vesper Catalog in Movies & Shows. Dot-source it, then pass the setting on:
#
#   . tool\tmdb-define.ps1
#   flutter build windows --profile --no-tree-shake-icons @TmdbDefine
#
# The key lives only in D:\Vesper\certificates\tmdb-key.txt, never in the repo,
# and this prints nothing. With no file, $TmdbDefine is empty and the build has
# no built-in key. See docs/RUNBOOK.md.
$TmdbDefine = @()
$tmdbKeyFile = if ($env:VESPER_TMDB_FILE) { $env:VESPER_TMDB_FILE } else { 'D:\Vesper\certificates\tmdb-key.txt' }
if (Test-Path $tmdbKeyFile) {
  $tmdbKeyText = (Get-Content -Raw $tmdbKeyFile).Trim()
  if ($tmdbKeyText) { $TmdbDefine = @("--dart-define=VESPER_TMDB=$tmdbKeyText") }
  Remove-Variable tmdbKeyText
}
