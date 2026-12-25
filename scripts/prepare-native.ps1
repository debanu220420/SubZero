param(
  [string]$AndroidSdk = "$env:LOCALAPPDATA\Android\Sdk",
  [string]$NdkVersion = "29.0.14206865",
  [string]$CmakeVersion = "3.31.6",
  [string]$LlamaSource = "",
  [string]$BuildDir = ""
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
if (!$LlamaSource) { $LlamaSource = Join-Path $root '.native-build\llama.cpp' }
if (!$BuildDir) { $BuildDir = Join-Path $root '.native-build\android' }
$commit = '3740a6b6097193dd048f37b678ca900887a868f7'
$modelRev = '9217f5db79a29953eb74d5343926648285ec7e67'
$modelHash = '74a4da8c9fdbcd15bd1f6d01d621410d31c6fc00986f5eb687824e7b93d7a9db'
$modelDir = Join-Path $root 'android\app\src\main\assets\models'
$licenseDir = Join-Path $root 'android\app\src\main\assets\licenses'
$jni = Join-Path $root 'android\app\src\main\jniLibs\arm64-v8a'
New-Item -ItemType Directory -Force $modelDir,$licenseDir,$jni,(Split-Path $LlamaSource),$BuildDir | Out-Null
$model = Join-Path $modelDir 'qwen2.5-0.5b-instruct-q4_k_m.gguf'
if (!(Test-Path -LiteralPath $model)) {
  curl.exe -fL --retry 2 "https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF/resolve/$modelRev/qwen2.5-0.5b-instruct-q4_k_m.gguf" -o "$model.part"
  if ($LASTEXITCODE -ne 0) { throw 'Model download failed' }
  if ((Get-FileHash -LiteralPath "$model.part" -Algorithm SHA256).Hash.ToLower() -ne $modelHash) { throw 'Model hash mismatch' }
  Move-Item -LiteralPath "$model.part" -Destination $model
}
if ((Get-FileHash -LiteralPath $model -Algorithm SHA256).Hash.ToLower() -ne $modelHash) { throw 'Invalid local model' }
if (!(Test-Path -LiteralPath (Join-Path $LlamaSource '.git'))) {
  git clone --no-checkout https://github.com/ggml-org/llama.cpp.git $LlamaSource
  if ($LASTEXITCODE -ne 0) { throw 'llama.cpp clone failed' }
}
git -C $LlamaSource checkout --detach $commit
if ($LASTEXITCODE -ne 0) { throw 'Could not checkout pinned llama.cpp commit' }
if ((git -C $LlamaSource rev-parse HEAD).Trim() -ne $commit) { throw 'llama.cpp revision mismatch' }
Copy-Item -LiteralPath (Join-Path $LlamaSource 'LICENSE') -Destination (Join-Path $licenseDir 'llama.cpp-LICENSE') -Force
curl.exe -fL "https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF/resolve/$modelRev/LICENSE" -o (Join-Path $licenseDir 'Qwen-LICENSE')
if ($LASTEXITCODE -ne 0) { throw 'Qwen license download failed' }
$ndk = Join-Path $AndroidSdk "ndk\$NdkVersion"
$llvm = Join-Path $ndk 'toolchains\llvm\prebuilt\windows-x86_64\bin'
$cmake = Join-Path $AndroidSdk "cmake\$CmakeVersion\bin\cmake.exe"
$ninja = Join-Path $AndroidSdk "cmake\$CmakeVersion\bin\ninja.exe"
$env:CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER = Join-Path $llvm 'aarch64-linux-android24-clang.cmd'
$env:RUSTFLAGS = '-C link-arg=-Wl,-z,max-page-size=16384'
rustup target add aarch64-linux-android
if($LASTEXITCODE -ne 0){throw 'Rust Android target unavailable'}
Push-Location (Join-Path $root 'native\router')
try {
  cargo test --locked
  if($LASTEXITCODE -ne 0){throw 'Rust tests failed'}
  cargo build --locked --release --target aarch64-linux-android
  if($LASTEXITCODE -ne 0){throw 'Rust build failed'}
  Copy-Item -LiteralPath 'target\aarch64-linux-android\release\libflux_router.so' -Destination $jni -Force
} finally { Pop-Location }
& $cmake -S (Join-Path $root 'native\local') -B $BuildDir -G Ninja "-DCMAKE_MAKE_PROGRAM=$ninja" "-DCMAKE_TOOLCHAIN_FILE=$ndk\build\cmake\android.toolchain.cmake" '-DANDROID_ABI=arm64-v8a' '-DANDROID_PLATFORM=android-24' '-DANDROID_STL=c++_static' '-DCMAKE_BUILD_TYPE=Release' "-DLLAMA_SOURCE=$LlamaSource"
if($LASTEXITCODE -ne 0){throw 'CMake configure failed'}
& $cmake --build $BuildDir --target flux_local -j 4
if($LASTEXITCODE -ne 0){throw 'llama.cpp build failed'}
Copy-Item -LiteralPath (Join-Path $BuildDir 'libflux_local.so') -Destination $jni -Force
& (Join-Path $llvm 'llvm-strip.exe') --strip-unneeded (Join-Path $jni 'libflux_local.so')
Write-Host 'Native libraries and verified model prepared.'

