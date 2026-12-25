## Context

See docs/Subzero_PRD.md, docs/Subzero_TRD.md and the supplied Stitch export. The source of truth for capability is runtime readiness, not visual mock data.

## Goals / Non-Goals

**Goals:** minimize idle work, preserve explicit trust boundaries, implement actual token streaming, cancellation, bounded memory and secure local storage.

**Non-Goals:** cloning a proprietary UI, pretending unsupported provider features exist, bypassing provider quotas, or shipping an unverified model.

## Decisions

- Flutter UI and async I/O; shared HTTP client per conversation engine with no idle polling. Rust route selection through a small C ABI; native Android owns Keystore, SQLite, document picking and voice.
- Local inference uses a separate JNI wrapper over llama.cpp with a verified model, single generation and explicit cancellation. It never silently routes to cloud.
- Keep temporary messages only in memory, disable history writes, and discard on exit. The remote provider's retention policy still applies.
- Pin HTTPS origin, disable redirects, model capability declarations are user-configurable, and do not retry after any delivered token.
- Bound file size, context and generation; OS thermal status drives conservative local profiles.

## Risks / Trade-offs

- A 0.5B local model is fast relative to larger models but not equivalent to premium cloud models.
- Voice recognition and installed TTS voices differ by phone. Realtime voice is separately capability-gated.
- Final performance, privacy declarations and Play Protect assessment require a physical device, signed release and verification.
