# Subzero (v1.9.1)

Subzero is an Android playground for your own AI gateways and on-device chat with bundled Qwen2.5 0.5B. The current build targets ARM64 devices and supports Android 7+ where platform capabilities permit.

Previously released as Flux AI. The Android application ID is retained for upgrade compatibility.
## Key features

- **Multi-provider chat** with custom HTTPS gateways, model discovery, and streaming.
- **Multi-key routing** with configurable key selection and shared-quota handling.
- **On-device Qwen** for text chat offline.
- **Animated glass reasoning switcher** with tap and drag controls, Medium as the default, and five levels for compatible NVIDIA NIM models.
- **Attachments and voice** with model-dependent input support and on-device speech where available.
- **Temporary chat** with local history controls and a cloud destination confirmation.

## Installation

See [GitHub Releases](https://github.com/debanu220420/Flux-AI/releases) for published ARM64 APKs. To build a test APK from this checkout, follow the Quick start below.

## Quick start

```powershell
git clone https://github.com/debanu220420/Flux-AI.git
cd Flux-AI
```

### Build the APK
Prerequisites: Flutter 3.50.3 / Dart 3.14.3, Java 21, Android SDK API 37, NDK 29.0.14206865, CMake 3.31.6, Git and Rust. Add Flutter and Rust to PATH. In PowerShell:

```powershell
.\scripts\prepare-native.ps1
.\scripts\build-android.ps1
```

The repository omits the 491,400,032-byte model and generated native binaries; the script fetches the pinned Qwen revision, verifies its SHA-256, and builds native libraries from a pinned llama.cpp commit plus the included Rust router.
 
## Configure your provider
- New chat > model selector > Add provider (or Providers).
- Set a unique label, HTTPS base gateway (e.g. `https://api.example.com/v1` for OpenAI-compatible, `https://api.anthropic.com/v1`, or Gemini `https://generativelanguage.googleapis.com/v1beta`), API protocol and exact model ID(s).
- Manage keys: add multiple distinct credentials, configure key-selection strategy. Shared quota is the default. Only enable independent quota rotation if permitted by the provider.
- Choose model or Auto cloud. The app confirms the destination before each cloud request. Local Qwen never falls back to cloud.
- Use the composer attachment, effort and voice controls. Text/code and configured vision image requests are supported; raw file bytes are not retained in saved history.

## Credentials and local files

Enter provider keys inside Subzero. Android Keystore protects the credentials stored on the device. Keep signing keys, local SDK settings, and provider credentials out of Git.

## Architecture
Flutter UI and provider transport (asynchronous HTTP/SSE, bounded request size and retries) -> Rust C ABI for key ranking -> Android MethodChannel for AES-GCM Keystore vault, SQLite, file picker, speech recognition and TTS. Kotlin native runtime invokes pinned llama.cpp through JNI. The default GGUF is embedded in the APK. It is verified during extraction to app-private no-backup storage and memory-mapped during inference.

## Current limitations and release gates

Subzero supports in-app response reporting. Set `FLUX_REPORT_URL` at build time to enable report delivery. OpenAI Responses streaming, opt-in PDF input, response provenance and reported usage remain available. The Android App Bundle and internal Realtime voice build are covered in [Android release preparation](docs/Release_Preparation.md).
- Realtime audio needs an authorized provider and device test. Office extraction, tool execution, detailed model capability schemas, grouped quota accounting, billing and encrypted history are outstanding. Play Asset Delivery needs an installation test.
- OS recognition availability depends on phone and installed speech service. Offline is default; cloud recognition is explicitly enabled.
- Local model is 0.5B and text-only, with 2048 context and 512 output cap, one generation at a time, 2–4 CPU threads according to device state. First use needs ~491 MB additional private storage and can take time. No measured performance or battery claims until physical benchmarks.
- Android release-mode APK currently uses debug signing strictly for internal testing. Production requires a dedicated signing key, Play policy review, Data safety declarations, installation checks, and an install-time model asset delivery plan (the base APK exceeds Play's typical base module size limit).
- API adapters tested against event fixtures, not live user credentials. No emulated or physical Android device was connected in the build environment. The app has not yet been installed or exercised on a phone.
- Flutter 3.50's bundled Material API and flutter_markdown are deprecated; they remain functional in this pinned build. Migrate after the MVP.
 
## References and assets

- [Product requirements](docs/Subzero_PRD.md)
- [Technical requirements](docs/Subzero_TRD.md)
- [OpenSpec](openspec/)
- [Qwen2.5 0.5B Instruct GGUF](https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF/tree/9217f5db79a29953eb74d5343926648285ec7e67) (Apache 2.0)
- [llama.cpp](https://github.com/ggml-org/llama.cpp/tree/3740a6b6097193dd048f37b678ca900887a868f7) (MIT)
- [Font assets and licenses](assets/fonts/)
