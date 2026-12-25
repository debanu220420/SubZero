## Why

Build Flux AI as a private-by-default, lightweight Android playground for user-owned AI gateways with a local-first inference option and clear capability boundaries.

## What Changes

- Flutter Material 3 application based on the supplied Stitch designs.
- Secure multi-provider key vault, model catalog, true streaming and bounded key rotation.
- Local SQLite chat history, ephemeral temporary chat, attachment picker, and voice interaction.
- Native Rust routing; native local inference when the verified model and runtime are installed.
- A reproducible build and explicit verification gates for Android API 37 and Play distribution.

## Capabilities

### New Capabilities

- `flux-mobile`: chat, playground, provider setup, native voice and offline inference integration.

## Impact

New application, native Android bridge and Rust core. No hosted backend is required. Remote requests use only the user's selected provider and credentials.
