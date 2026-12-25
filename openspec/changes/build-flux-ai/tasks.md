## 1. Implementation

- [x] 1.1 Scaffold Flutter Android project and design tokens.
- [x] 1.2 Implement Rust routing and tests.
- [x] 1.3 Implement HTTPS provider transport, streaming and cancellation.
- [x] 1.4 Implement Android secure vault and local history.
- [x] 1.5 Implement chat, model selection, providers, temporary chat and playground.
- [x] 1.6 Implement attachments, voice and local runtime boundary.
- [x] 1.7 Bundle verified Qwen GGUF and llama.cpp runtime.
- [x] 1.8.1 Implement OpenAI Responses text streaming, reasoning effort and opt-in PDF input. Cover terminal events and compatibility with fixtures.
- [x] 1.8.2 Implement an experimental OpenAI Realtime audio path with short-lived credentials, explicit consent, interruption and foreground audio cleanup.
- [ ] 1.8.3 Validate the realtime integration on Android with an authorized provider before enabling it in distribution builds. Verify live Responses interoperability.
- [x] 1.9 Display response provenance, duration and available provider token counts.
- [x] 1.10 Implement in-app reporting with an editable excerpt, explicit submission and a dedicated HTTPS endpoint. Add UI and transport regression tests.

## 2. Verification

- [x] 2.1 Run Rust and Flutter unit tests and static analysis.
- [x] 2.2 Build Android artifact.
- [ ] 2.3 Perform physical-device inference, voice, battery, thermal and latency tests.
  - 0.1.2 test attempt on 19 December 2026 at 04:31 UTC: the APK SHA-256 matched the build record. ADB listed no device. Offline Qwen, cancellation and Android voice remain unverified. The user will install the APK manually.
- [x] 2.4.1 Prepare install-time model delivery, a separate upload signing configuration and a draft release data inventory.
- [ ] 2.4.2 Verify install-time delivery on a device, configure owner-provided signing, test the live reporting destination and complete Play Console declarations.

- [x] 2.5 Verify the ARM64 APK signature and 16 KiB packaging, validate the bundle, and generate the local-testing Qwen split with the pinned model.
- [x] 2.6 Verify the TLS floor, certificate failure, cloud route authorization and redirect refusal with local fixtures. Verify the Voice entry and local generation/cancellation through the Flutter bridge.
- [ ] 2.7 Confirm 0.1.4 Qwen startup, cancellation, on-device speech and playback on the reported OnePlus 13R running Android 17.
- [x] 2.8 Verify finite UI motion, reduced-motion behavior, streaming update batching and idle animation callbacks with a controlled widget-test clock.
- [ ] 2.9 Compare frame timing and battery use of 0.1.4 and 0.1.5 on the same physical Android device.
- [x] 2.10 Require an explicit Save action for chat persistence and verify that generation and cancellation do not write history.
- [x] 2.11 Verify provider setup without a model ID, automatic discovery after key save, manual entry and preservation of keys and models when discovery fails.
- [x] 2.12 Verify the official Gemini Developer API preset and its three editable model IDs.
- [x] 2.13 Run host regressions for BUG-001, including dark and light quotes, picker MIME recovery, consent boundaries, Nemotron reasoning and empty replies, gateway edits and exact-key model-list tests.
- [ ] 2.14 Smoke-test BUG-001 on the rebuilt 0.7.1 Android APK with real screenshots and authorized NVIDIA NIM access.
