param([ValidateSet('development','production')][string]$Environment='development',[string]$Device)
Push-Location (Join-Path $PSScriptRoot '..')
try {
  if (!$Device) {
    $devices = @(flutter devices --machine | ConvertFrom-Json | Where-Object { $_.targetPlatform -like 'android-*' })
    if ($devices.Count -ne 1) { throw 'Connect one Android device or pass -Device with an ID from flutter devices.' }
    $Device = $devices[0].id
  }
  $target = if ($Environment -eq 'development') { 'lib/main_dev.dart' } else { 'lib/main.dart' }
  flutter run -d $Device --flavor $Environment -t $target
  exit $LASTEXITCODE
} finally { Pop-Location }
