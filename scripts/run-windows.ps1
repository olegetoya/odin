param([ValidateSet('development','production')][string]$Environment='development')
Push-Location (Join-Path $PSScriptRoot '..')
try {
  $target = if ($Environment -eq 'development') { 'lib/main_dev.dart' } else { 'lib/main.dart' }
  flutter run -d windows -t $target
  exit $LASTEXITCODE
} finally { Pop-Location }
