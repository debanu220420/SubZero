param([switch]$Distribution,[switch]$Realtime)
$ErrorActionPreference = 'Stop'
Push-Location (Join-Path $PSScriptRoot '..')
$oldPack=$env:FLUX_PACK
$oldDist=$env:FLUX_DISTRIBUTION
try {
  if ($Distribution -and $Realtime) { throw 'Realtime is internal only pending device validation.' }
  $reportUrl = $env:FLUX_REPORT_URL
  if ($Distribution) {
    $reportUri = $null
    if (!$reportUrl -or ![Uri]::TryCreate($reportUrl, [UriKind]::Absolute, [ref]$reportUri) -or
        $reportUri.Scheme -ne 'https' -or !$reportUri.Host -or $reportUri.Authority.Contains('@') -or
        $reportUrl.Contains('?') -or $reportUrl.Contains('#') -or $reportUrl -match '^https://[^/]*@') {
      throw 'Set FLUX_REPORT_URL to the approved HTTPS reporting endpoint without credentials, query or fragment.'
    }
    foreach ($key in 'FLUX_KEYSTORE','FLUX_KEY_ALIAS','FLUX_STORE_PASSWORD','FLUX_KEY_PASSWORD') {
      if (![Environment]::GetEnvironmentVariable($key)) { throw "Missing $key" }
    }
  }
  $env:FLUX_PACK='1'
  $env:FLUX_DISTRIBUTION=if ($Distribution) {'1'} else {'0'}
  $source='android/app/src/main/assets'
  $name='qwen2.5-0.5b-instruct-q4_k_m.gguf'
  $pack='android/qwen/src/main/assets/models'
  New-Item -ItemType Directory -Force -Path $pack,'android/app/packBase/licenses' | Out-Null
  Copy-Item "$source/licenses/*" 'android/app/packBase/licenses/' -Force
  if (!(Test-Path "$pack/$name")) { Copy-Item "$source/models/$name" "$pack/$name" }
  if ((Get-FileHash "$pack/$name").Hash -ne '74a4da8c9fdbcd15bd1f6d01d621410d31c6fc00986f5eb687824e7b93d7a9db') {throw 'Staged model hash mismatch'}
  $flag=if ($Realtime) {'true'} else {'false'}
  flutter build appbundle --release --no-pub --target-platform android-arm64 "--dart-define=FLUX_REALTIME=$flag" "--dart-define=FLUX_REPORT_URL=$reportUrl"
  if ($LASTEXITCODE) {throw 'Bundle build failed'}
} finally {
  $env:FLUX_PACK=$oldPack
  $env:FLUX_DISTRIBUTION=$oldDist
  Pop-Location
}
