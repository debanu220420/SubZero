param([string]$Flutter = 'flutter',[switch]$PrepareNative,[switch]$Realtime)
$ErrorActionPreference='Stop'
Push-Location (Resolve-Path (Join-Path $PSScriptRoot '..'))
try {
  if($PrepareNative){ & "$PSScriptRoot\prepare-native.ps1" }
  $model='android\app\src\main\assets\models\qwen2.5-0.5b-instruct-q4_k_m.gguf'
  if(!(Test-Path -LiteralPath $model)){throw 'Run scripts/prepare-native.ps1 first.'}
  if((Get-FileHash $model -Algorithm SHA256).Hash.ToLower() -ne '74a4da8c9fdbcd15bd1f6d01d621410d31c6fc00986f5eb687824e7b93d7a9db'){throw 'Model SHA256 mismatch'}
  & $Flutter pub get
  if($LASTEXITCODE -ne 0){throw 'Dependency resolution failed'}
  & $Flutter test
  if($LASTEXITCODE -ne 0){throw 'Flutter tests failed'}
  $flag=if ($Realtime) {'true'} else {'false'}
  & $Flutter build apk --release --target-platform android-arm64 --split-per-abi "--dart-define=FLUX_REALTIME=$flag" "--dart-define=FLUX_REPORT_URL=$env:FLUX_REPORT_URL"
  if($LASTEXITCODE -ne 0){throw 'Android build failed'}
  Write-Host 'Internal test APK: build/app/outputs/flutter-apk/app-arm64-v8a-release.apk'
}finally{Pop-Location}

