# Subzero — Technical Requirements Document (TRD)

**Version:** 1.0 | **Date:** 18 December 2026  
**Status:** Pre-build implementation baseline  
**Companion:** Subzero_PRD.md | **Detailed research baseline:** Subzero_Prebuild_Plan.md, revision 2.1

## 1. Engineering objectives

Build an Android-first, local-first Flutter app with an embedded Rust routing library and a native llama.cpp inference engine. Achieve true streaming, responsive interaction, low idle resource use and high performance per watt. Treat the PRD's FR/NFR IDs as acceptance requirements. This TRD defines the implementation choices, boundaries, data contracts, validation and release sequence.

No existing Flutter product is assumed. The prior static CreamyRouter v1.0.1 review identified useful multi-key routing, health tracking and provider integrations, plus desktop-centric behavior to rectify. No Android runtime or battery benchmark has yet been performed.

## 2. Technology decisions

| Concern | Initial choice | Rationale |
|---|---|---|
| Frontend | Flutter stable + Dart, Material 3 | Portable, native-style UI and fast iteration |
| App state | Riverpod | Scoped reactive state and async operations |
| Navigation | GoRouter | Structured navigation and deep-link-compatible route definitions |
| Android | Target/compile SDK 37, proposed minSdk 29, arm64-v8a | Android 17 target with older supported-device validation |
| Platform services | Kotlin platform channel APIs | Keystore, file pickers, lifecycle, audio, memory/thermal signals |
| Rust bridge | flutter_rust_bridge | Typed async Dart–Rust interface and stream events |
| Native core | Rust library crate, Tokio bounded runtime, serde | Async routing/transport logic without HTTP server |
| Network | reqwest + rustls, pooled clients per trust config | Reuse connections, TLS validation, streaming |
| Model runtime | llama.cpp pinned version, NDK/CMake compiled native code | GGUF quantized local inference, ARM runtime dispatch |
| Database | Drift + SQLite | Transactional local history and configuration |
| Credentials | Keystore-backed authenticated encryption | Device-protected key material and encrypted payload storage |
| Build | Gradle/AGP, Android SDK/NDK, Cargo, CMake, AAB | Signed distribution and device-specific packaging |
| Test/measurement | Rust tests, Flutter widget/integration, Macrobenchmark, Perfetto, DevTools, llama-bench | Correctness and measured performance |

Select exact compatible versions in M0 from installed SDK/Flutter/AGP/NDK support matrices; pin Cargo.lock, pubspec.lock, native runtime revision, Gradle and model asset manifest. Do not fabricate versions before verification. Confirm Flutter Android embedding and all plugins support SDK37/16 KB memory pages. The default model Qwen2.5-0.5B-Instruct Q4_K_M official GGUF weighs ~491 MB; its Apache-2.0 metadata and exact pinned license/notice must accompany distribution.

## 3. Architecture and boundaries

```mermaid
flowchart TD
    UI["Flutter screens"] --> CT["Conversation controller"]
    CT --> DB["Drift / SQLite"]
    CT --> PL["Android platform services"]
    CT --> FFI["Typed Rust bridge"]
    FFI --> RC["Rust request and routing core"]
    RC --> CP["Cloud protocol adapters"]
    RC --> LI["Local inference adapter"]
    CP --> API["User-configured gateways"]
    LI --> LL["llama.cpp native API"]
    LL --> GG["Bundled Qwen GGUF"]
    PL --> KV["Keystore-backed credential vault"]
    PL --> AU["Audio, pickers and lifecycle"]
    CT --> RP["Consent and report workflow"]
```

- One Android application process, lazy Rust runtime, bounded local worker. No Axum server, listening port, Ollama daemon or periodic health scanner in production.
- Dart owns screen state, user consent, conversation persistence, model/provider settings and selection UI. Kotlin owns Android-specific lifecycle/permissions/secure storage implementations.
- Rust owns immutable request snapshots, capability constraints, candidate ranking, credential reference selection, network dispatch, stream parsing, usage and health classification. It performs no ordinary conversation persistence.
- Local wrapper owns model context, KV state, cancellation flag and .gguf access; expose a narrowly scoped FFI interface. Do not export native pointer management to widgets.
- The vault authorizes a specific selected credential for the expected origin only. Resolve it just in time through a typed platform/bridge path and never store it in Rust config snapshots, event payloads or diagnostics.
- Content reporting may use a separate minimal HTTPS destination. This is excluded from the inference transport path and sends only user-reviewed report payload.

### Planned module layout

```text
flux-ai/
  docs/
    Subzero_PRD.md
    Subzero_TRD.md
    architecture.md
    privacy-data-map.md
    release-checklist.md
  app/
    lib/
      app/
      core/
        data/
        platform/
        bridge/
        design_system/
      features/
        chat/
        models/
        providers/
        routing/
        attachments/
        voice/
        playground/
        usage/
        settings/
    android/
    test/
    integration_test/
  rust/
    src/
      lib.rs
      request.rs
      events.rs
      router.rs
      health.rs
      providers/
      local/
    tests/
  native/
    llama_cpp/
  model_assets/
    manifest.json
    licenses/
  benchmarks/
```

Keep logical packages first. Split into more packages only when it improves validated build isolation. Keep large model files out of normal Git source history. Build/release pipeline provisions pinned verified assets.

## 4. CreamyRouter audit and migration (FR-04–06, NFR-02–03, NFR-10)

| Original element | Mobile decision |
|---|---|
| main.rs, api.rs, Axum HTTP server | Exclude; typed library entry points |
| router.rs, telemetry.rs | Independently implement or port with license authorization; health, bounded attempts and key affinity |
| OpenAI-compatible adapter forcing stream:false | Replace with actual SSE consumption and normalized events |
| Protocol translators | Native outbound API adapters |
| Ollama classification and warm-up | Exclude daemon; deterministic local ranking, no model inference to route cloud prompts by default |
| JSON configuration/cache/memory | Replace with typed settings and transactional SQLite; no semantic cache default |
| Disk vault/master.key | Android Keystore-backed credential vault |
| Request/response preview telemetry | Remove content previews |
| Ten-second web dashboard polling | Demand-driven native state |
| Agent/pipelines/MCP server | Deferred; allowlisted tools only if later implemented safely |

The source archive lacks a visible LICENSE file or Cargo package license declaration. Verify upstream rights/permission before code reuse or redistribution. An independent implementation based on architectural behavior may proceed. Do not copy source into a public project without proof of authorization.

## 5. Domain data and bridge contract

### 5.1 Core types

Logical schema; concrete types should be generated/shared through a typed bridge as supported by the selected toolchain.

```text
ProviderConfig {
  id, label, protocol, canonical_base_url, enabled, priority,
  credential_refs[], models[], quota_group_ids[], allowed_headers,
  request_timeout, routing_policy
}
CredentialRef { id, provider_id, label, masked_suffix, enabled, quota_group_id }
ModelSpec {
  id, provider_id, display_name, context_window?, max_output?,
  capabilities: text | vision | document | audio | tools | streaming,
  supported_effort_values[], supported_params[], price_metadata?
}
ChatRequest {
  request_id, conversation_id?, privacy_mode, destination_policy,
  selected_provider_id?, model_id, routing_strategy,
  messages[], attachment_refs[], generation_options, profile
}
GenerationOptions {
  system_prompt?, temperature?, top_p?, max_output_tokens?,
  effort?, response_format?, tool_schema?
}
RouteDecision { provider_id, model_id, key_ref_id?, fallback_count, reason, local }
Usage { input_tokens?, output_tokens?, total_tokens?, source, estimated_cost? }
CoreError { code, safe_message, retryable, retry_after?, request_id }
```

No plaintext credential fields in settings, database configuration, event or request traces. Any actual secret resolution uses an ephemeral protected path separate from normal DTOs, and the secret is scoped to the expected origin. Use integer or decimal quantities for quotas and prices where precision matters; absence is distinct from zero. Preserve provider-provided identifiers, avoid ambiguous cross-provider model IDs.

### 5.2 Bridge operations

| Operation | Result |
|---|---|
| initialize(config snapshot) | Ready metadata, native/runtime capability |
| updateProviderCatalog(snapshot) | Atomic validated configuration revision |
| validateProvider(provider, credential_ref) | Explicit connection-test/model-discovery outcome |
| listCapabilities() | Catalog and local readiness |
| startGeneration(request) | Request handle and ordered event stream |
| cancel(request_id) | Acknowledged cancellation or already completed |
| releaseLocalModel() | Idempotent resource release |
| updateLifecycleState(state) / updateThermalState(state) | Bounded state update |
| report status via app service | User-consented delivery result independent of inference |

Event shape: request_id, sequence, event_type, timestamp/duration as appropriate, safe payload. Types: queued, loadingModel, connecting, routeSelected, textDelta, toolDelta (only when supported), usage, completed, cancelled, error. Events are ordered per handle. Terminal event exactly once. First meaningful delta delivered promptly; subsequent deltas coalesced, bounded backpressure, final flush. No silent dropped deltas. Ignore stale events after cancellation or conversation switch.

### 5.3 Request lifecycle

```mermaid
stateDiagram-v2
    [*] --> Created
    Created --> Validated
    Validated --> Rejected: Invalid capability or policy
    Validated --> Queued
    Queued --> Connecting
    Connecting --> Streaming: First output
    Connecting --> Connecting: Safe bounded retry
    Connecting --> Failed: Retry exhausted
    Streaming --> Completed
    Streaming --> Interrupted: Upstream failure
    Queued --> Cancelled: Stop
    Connecting --> Cancelled: Stop
    Streaming --> Cancelled: Stop
    Completed --> [*]
    Failed --> [*]
    Interrupted --> [*]
    Cancelled --> [*]
    Rejected --> [*]
```

Local requests use loading/prefill rather than network connecting. For non-streaming-only provider, show waiting then final response; do not fabricate deltas. Preserve partial response on interruption. Persist normal-chat final state transactionally; temporary chat remains ephemeral. Cancel propagation stops active HTTP consumption or local native decode at safe boundaries. Remote provider may already have incurred charges.

## 6. Provider adapter and routing (FR-03–06, FR-11, FR-14)

### 6.1 Provider support

| Adapter | Priority | Protocol behavior |
|---|---|---|
| OpenAI-compatible Chat Completions | First/P0 | Custom URL, bearer/custom headers, model listing when available, true SSE parser |
| OpenAI Responses | P1 | Responses event mapping, documented model options and file/reference support where verified |
| Anthropic Messages | P1 | Messages content blocks, SSE, model-specific effort/thinking options |
| Gemini native | P1 | Native generate/stream API, mapped multimodal parts and supported parameters |
| OpenAI-compatible variants | P0/P1 | Custom gateways including user-supplied services; manual model catalog if discovery unavailable |
| Realtime voice | P2 | Verified provider-specific WebRTC or WebSocket adapter, short-lived credentials where supported |

The adapter API normalizes requests/events without assuming one vendor's model-list endpoint, auth header, effort parameter, content structure or streaming semantics. Validate capability constraints before dispatch. No fake web/search/audio/tool results. Maintain explicit compatibility fixtures and user overrides. Keep custom URLs and secrets tied to their origin, with valid TLS and restricted redirects.

### 6.2 Eligibility and scoring

1. Validate nonempty message and supported content/options. Resolve exact selected model or Auto with user-defined policy.
2. Determine allowed destination set, local/cloud boundary, allowed model tiers/capabilities and quota groups.
3. Exclude disabled/cooling-down keys, open provider circuit, unavailable/locked model, incompatible model, exceeded shared quota or budget.
4. Manual routes remain authoritative. For Auto, rank by user priority, current health, observed latency, available quota, known cost and context fit; deterministic tie-break. Initial strategies manual, priority, round robin, least busy and smart. Add others as tests justify them.
5. Select one eligible key from provider pool. Use per-key status, in-flight count and optional session affinity. Snapshot config revision and never hold global locks across network I/O.
6. Execute through selected adapter. Record actual route metadata and update health on terminal event, with consent and without message content.
7. If no eligible candidate, expose explanation (keys disabled, exhausted, unsupported or offline) and recovery actions. Do not invent fallback.

### 6.3 Resilience matrix

| Condition | Behavior |
|---|---|
| 400 | Inspect structured error; invalid parameter/payload remains request error. Only model-specific issue may exclude that model. |
| 401 | Mark invalid credential, require correction, do not keep retrying same key |
| 403 | Distinguish permission/quota/model restrictions; do not assume every failure is key-specific |
| 404 | Validate endpoint/model; isolate only confirmed model mismatch |
| 429 | Honor Retry-After, apply per-key/shared quota cooldown as appropriate; avoid circumvention of provider terms |
| 502/503/504 | Bounded jittered retry if no output and request replay is safe |
| Transport ambiguity | No automatic expensive duplicate if billing/acceptance is uncertain; expose retry option |
| After any output | No automatic cross-provider replay; preserve partial content |
| User cancellation | Stop local work/stream and ignore late events |
| Provider repeated transient failures | Closed → Open → HalfOpen → Closed with bounded probe on user-driven request |
| Network offline | No continuous retry/polling; local remains available |

Max two total retries initially within a bounded request deadline. Respect shared project/account quotas and provider policies. The circuit breaker is distinct from credential cooldown and model availability. Use monotonic time for timers; persist only safe metadata where needed. Aggregate counters exclude intentional cancel from provider failures.

### 6.4 Streaming implementation

Incremental SSE parser handles split UTF-8 boundaries, lines/events across network chunks, multiline data, finish markers, usage, tool deltas, disconnect and malformed frames. Parse vendor event shape explicitly. Do not accumulate full response before rendering. Bound parser buffer and event queue, cap message/attachment size, provide backpressure. Record upstream first meaningful delta timestamp versus visible UI delivery. Non-streaming provider is explicitly labeled.

## 7. On-device inference (FR-01, FR-16, NFR-05–08)

Model: official Qwen2.5-0.5B-Instruct GGUF Q4_K_M. Official file size 491 MB. Pin exact revision and SHA-256; reviewed hash is 74a4da8c9fdbcd15bd1f6d01d621410d31c6fc00986f5eb687824e7b93d7a9db. Verify exact source and license before build. Q4_0 (429 MB) and Q3_K_M (432 MB) may be developer benchmark alternatives; ship one selected model, compare output quality and safety before switching.

### 7.1 Runtime

- Load through llama.cpp native library only when first local prompt arrives. Use a dedicated bounded worker and mmap where backed by a suitable file. Avoid loading duplicate full buffers and unnecessary mlock.
- One model instance and one local decode; no daemon, warm-up on startup or background classifier inference.
- Use runtime ARM feature detection and compatible optimized kernels (NEON/DotProd/I8MM/KleidiAI where appropriate). Do not force an unsupported instruction set on older ARM64.
- Use exact model chat template and tokenizer. Reserve output budget before generation. Validate actual context against system prompt, user message and history. Explain overflow and let the user shorten or start a new context; avoid silent text loss.
- Reuse in-memory KV cache for exact unchanged prefix within one local conversation. Invalidate on edits, template/model/system changes, unrelated session or context mismatch. Discard temporary KV state at end; no persisted cache.
- Use separate prefill and decode thread counts, bounded batch/microbatch. Initial sweep decode 1/2/4 threads, prefill 2/4, batch 64/128/256. Use default supported KV precision, test lower precision only after quality and stability checks.
- Native cancellation flag checked during supported stages; release context safely after terminal event. On thermal/memory/system constraints reduce subsequent workload or stop with visible message. No forced realtime priority or CPU affinity.
- GPU/Vulkan/NPU acceleration only when supported and measured against CPU end-to-end including memory transfer and thermal conditions. CPU fallback remains available.

### 7.2 Performance profiles

| Setting | Battery saver | Balanced default | Performance |
|---|---:|---:|---:|
| Context starting budget | 1024 | 2048 | 4096 |
| Default output cap | 128 | 256 | 512 |
| Decode threads starting range | 1–2 | 2–4 | Device-tuned bounded |
| Concurrent local requests | 1 | 1 | 1 |
| UI streaming flush after first delta | 50–100 ms | 33–50 ms | Measured frame cadence |
| Retention | Short/no warm wait | Short adaptive warm window | Brief reuse only while active |

Tune idle unload via 0/15/30/60-second warm-window test, comparing multi-turn energy and RAM. Do not retain model across background idle. Android thermal callback, low memory/lifecycle and system Battery Saver can limit resource use. Preserve model and privacy choice; explain changes to effective context/output where needed. A lower power mode never sends content to cloud automatically.

### 7.3 Model delivery

- Play route: evaluate install-time AI pack (currently beta per reviewed Android documentation) or supported install-time asset pack; verify device eligibility, size, actual package installation and file access. Fresh completed install must operate offline. Fast-follow download cannot fulfill instant offline contract.
- Sideload: signed APK or compatible installable split bundle with model asset. Developer shell builds with fixture model are labeled.
- Verify asset SHA-256, model type and available space. Extract atomically into private storage only when necessary. Avoid a second retained weights copy. Update model/runtime via authorized distribution. Model weights are data, native executable code ships in signed app.

## 8. Persistence and privacy (FR-07–09, FR-14–15, NFR-10–11)

### 8.1 SQLite schema

| Entity | Essential fields / relationships |
|---|---|
| providers | id PK, label, protocol, canonical URL, enabled, priority, settings, revision |
| credential_refs | id PK, provider_id FK, vault_ref, label, masked_suffix, enabled, quota_group_id |
| quota_groups | id, provider/account scope, configured limits, safe reset metadata |
| models | composite provider_id + model_id key, capability JSON or typed columns, options, context, pricing source |
| conversations | id, title, created/updated, selected model/provider, pin/archive state |
| messages | id, conversation_id FK, sequence, role, content, status, request_id, routing provenance, created/updated |
| attachments | id, owner/message FK, scoped URI or private relative path, MIME, bytes, processing state |
| presets | id, name, model/provider preference, compatible options, system prompt |
| usage_events | run_id, optional conversation_ref, provider/model/key_ref, timestamps, counts, estimate flags, terminal status |
| routing_health | provider/key/model refs, safe status, observed metrics, cooldown metadata |
| model_manifest | id, revision, checksum, asset location, installed size, ready state |
| settings | typed preferences or versioned key/value |

Use unique request/message IDs, foreign keys, indexes on conversation order and updated_at, normalized catalog where practical, immutable credential identifiers. Use DB transactions and migrations. Page history and search indexes. Batch normal-chat partial checkpoints initially 1–2 seconds and final flush; no write per token. Never include secret values or content previews in operational metrics. Private attachments and search indexes obey deletion and retention. Crash recovery cleans orphan staging and incomplete state.

### 8.2 Secure credentials

Use Android Keystore-generated non-exportable key material to encrypt secret payloads with authenticated encryption (e.g. AES-GCM with unique nonce and appropriate associated data/credential identity). Keep encrypted vault and backup exclusions in app-private storage. Do not store raw encryption master key next to ciphertext or use a hard-coded developer key. Handle key invalidation/backup restore with re-entry or explicit recovery states. Mask secrets in UI, never log them, exclude them from ordinary exports. Confirm actual HTTPS destination before credential binding; never forward Authorization on cross-origin redirect.

Direct mobile BYOK is supported only where provider terms/credential design permit it. Server-only or developer-owned long-lived secrets require user-controlled backend/credential broker, short-lived tokens or supported scoped credentials. Mobile Keystore does not guarantee secret protection on a compromised device.

### 8.3 Temporary chat

Memory-only conversation, draft and temporary KV state. Exclude from history, search, response cache, analytics and crash payloads; no automatic title generation requests. Any required file staging is short-lived, app-private and cleaned on end/startup. Cloud provider retention policies still apply. Request storage opt-out where supported, with accurate disclosure. Explicit transfer approval before sending local history or attachments to cloud. Report content from temporary mode only when the user specifically reviews and authorizes it.

## 9. Security, network trust and compliance (FR-09, FR-17, NFR-10, NFR-13)

| Risk | Implementation |
|---|---|
| Gateway credential leakage | Canonical validated scheme/host/port/origin, HTTPS default, standard TLS validation, constrain redirects, no key in URL where header supported |
| Custom header misuse | Valid header names/values, prohibit conflicting auth/hop-by-hop injection; model output cannot edit settings |
| Unauthorized network/tool activity | No arbitrary shell/tool execution or private-network scans; user-configured LAN gateway distinct from untrusted model-generated URLs. Any future fetch tool checks resolved IP and redirect/DNS rebinding boundaries |
| Secret disclosure | Build secret scan, no key/URL query leakage into diagnostics, no developer keys in APK, no plaintext backup/export |
| Malicious attachments | MIME sniffing, size/context bounds, safe bounded parsers, archive expansion limits, cancellation and cleanup |
| Model supply chain | Pinned revision, checksum, verified release, license/SBOM and dependencies; no native executable downloads |
| Background resources | No idle workers, broad battery exemption, hidden recording or persistent server |
| Permissions | INTERNET/network state as needed; RECORD_AUDIO requested at voice start, exact camera permissions only if needed, system pickers for files/photos; avoid broad storage, contacts, SMS, overlay, accessibility service and package installation |
| Generative safety | Appropriate local/cloud input/output safety checks and provider safety signals, adversarial validation, Report response action and functional delivery |
| Reporting privacy | User previews reason and selected content; consent before sending to developer endpoint, no key/unrelated transcript; fail visibly offline and do not silently persist temporary content |
| Distribution | Signed AAB, Play Data safety disclosure, privacy policy, content restrictions, approved update path, dependency review, 16 KB compatibility and Play pre-launch report |

No hidden bypass of Play Protect or Android memory/battery restrictions. Device and Network Abuse policy prohibits unauthorized runtime executable downloads and network abuse. Google Play AI-generated content policy requires appropriate safety prevention and reporting from inside app. Verify current policy and actual merged manifest before release. Approval cannot be guaranteed. All generated content and attached documents are untrusted input; execute no arbitrary instructions from them.

## 10. Frontend implementation and performance (FR-02, FR-03, FR-18, NFR-01–04)

Use PRD 16-screen map and token palette. Implement reusable widgets for chat message, composer, model/provider/key rows, settings group, status, attachment preview, route trace and dialogs/sheets. Prefer native Android affordances and platform pickers. Use responsive width-based structure for phones and split panes on larger displays. Do not implement a webview UI.

- Render chat shell immediately. Load settings then paged recent history. Initialize native runtime on first use and defer optional processors. No network or model warmup at launch.
- ListView.builder/SliverList, stable keys, localized Riverpod state, const static widgets and scoped repaint boundaries. Avoid eager full transcript rendering and repeated whole-tree rebuilds.
- First rendered token immediately, coalesce active message deltas with bounded buffers. Incremental Markdown or bounded plain-text tail until stable, then finalize rich output. Cache completed parsing and code views as needed; no full transcript parse every token.
- CPU-heavy Dart parsing/image work and SQLite writes run off UI isolate where appropriate. Native inference/network on Rust/NDK workers. Avoid unnecessary copies across FFI, especially attachment bytes and full histories.
- Avoid expensive saveLayer/blur and endless animations. Retain the jade/ivory palette, accessible contrast, 48dp touch, native safe areas, keyboard insets, dynamic scale, reduced motion and visible error states.
- Track current request ID and terminal state in UI. Drafts survive normal-chat navigation; temporary content stays ephemeral. Send and Stop states cannot initiate unintended duplicate runs.
- Provide no-service/empty/incompatible model messages, permission denied, offline, rate limit/cooldown, local model loading/thermal/memory, partial stream and report action state.

## 11. Voice, attachments and playground (FR-10–13, FR-19–20)

### Voice
P1 STT→selected LLM→TTS. Use Android speech recognition when available; on-device only if verified, otherwise disclose/obtain cloud destination authorization. Realtime P2 is a separate supported adapter using short-lived session credentials where provider supports them. Start mic only after action, show mic/state, handle audio focus, Bluetooth, interruption, permission revoke, calls and session end. Bounded/reused audio buffers, suitable sample rate/codec, VAD/silence handling, lightweight waveform updates only while visible. Stop recorder/player/socket promptly. Appropriate foreground service declaration only if supported active background voice needs it. No always-listening default.

### Attachments
Pick with native photo picker/Storage Access Framework. Validate size, MIME, URI permission and context. Select compatible model. Local Qwen accepts text/extracted plain text only. For vision/document providers, confirm route and upload via supported method, preserve important image detail, optionally strip metadata, stream data when possible, avoid multiple Base64 copies. No silent truncation or upload to unexpected provider. MVP images/text/code/text-bearing PDFs; scan-only PDF/OCR and DOCX/XLSX/PPTX/video later subject to supported parser and measurement.

### Playground
Use same generation/routing service with separate explicit system prompt/options/preset. Show supported effort/temperature/top_p/output limit/tools/format only. Do not silently pass unsupported options. P2 comparison has explicit user trigger, bounded concurrency, separate response and usage attribution.

## 12. Power management and observability (NFR-05–09)

```mermaid
stateDiagram-v2
    [*] --> Idle
    Idle --> Cloud: Send cloud prompt
    Idle --> LocalLoading: Send local prompt
    LocalLoading --> LocalActive: Ready
    LocalActive --> Warm: Turn completes
    Warm --> LocalActive: Same session
    Warm --> Idle: Unload or timeout
    Cloud --> Idle: Complete or stop
    Idle --> Voice: User starts
    Voice --> Idle: End
    Warm --> Background: App hidden
    Idle --> Background: App hidden
    Background --> Idle: Return
```

Idle means no app-generated periodic requests, classifier, microphone, animation ticker or unnecessary wake lock. Listen to lifecycle, memory, connectivity and thermal callbacks. On UI hidden release reconstructible rendering/audio resources and local runtime when safe; interrupt normal local generation in background, preserve partial state. Retain short warm local interval only while foreground and justified by benchmark. On severe thermal conditions pause/cancel safely with user-visible state. Respect system Battery Saver and scheduler; do not lock high frequencies. Only active voice sessions may hold resources necessary for user-requested work.

Use a shared pooled HTTP client per trust configuration, HTTP/2 when negotiated, no idle pings, no background provider probes, no auto-title API by default. Batch nonurgent metadata and database writes. Store content-free local timing/usage by default, with capped retention. Do not send telemetry without explicit decision/updated disclosure.

### Benchmark protocol

Test on actual ARM64 entry-level 4 GB if supported, representative midrange 6–8 GB and flagship, including Android 17 and older supported OS. Verify 4 KB and 16 KB native compatibility separately. Compare variants on same device, fixed brightness/refresh/network/workload/room temperature, charger disconnected for drain tests, cool between runs. At least five trials where practical, report median/tail, conditions and sample size. Record model/runtime version, SoC, profile and backend.

| Scenario | Required measurement |
|---|---|
| Cold app and first local request | Time to interactive, model load, TTFT, PSS |
| Idle eight hours | Network/activity/wake locks/mic, baseline-adjusted battery |
| Mock SSE/live gateway | True first delta, UI delay, bytes/connection reuse, total latency, frame timing |
| 1/10/100 keys and mixed status | Internal routing p95, attempts, no unsolicited probes |
| Local fixed tokens | llama-bench 128/512/1024 prompt, 128/256 output, thread/batch grid, prefill vs decode, peak PSS and J/task |
| Local multi-turn | Prefix reuse, context validity, warm timeout variants and energy |
| Sustained local 10–15 min | Throughput degradation, thermal behavior, pause/recovery, energy |
| Voice 5 min | Latency, dropouts, mic session uptime, energy, interruption |
| Large/invalid files | Preprocess time, bytes, peak RAM, cancellation |
| Long history | Scroll/stream frames, disk writes, PSS, no corruption |

Tools: Flutter DevTools profile build, Android Macrobenchmark StartupTiming/FrameTiming, Perfetto, Android Studio Power Profiler/ODPM and Macrobenchmark PowerMetric on supported devices, adb batterystats, external meter when available; system-wide rails need matched baseline, acknowledge measurement uncertainty. llama-bench seed `llama-bench -m model.gguf -t 1,2,4 -p 128,512 -n 128,256 -r 5`. Its kernel metrics omit tokenization/sampling, so measure end-to-end separately. Compare J per completed task, J/generated token, quality, TTFT and sustained tokens/s. mWh = J/3.6.

### Initial budgets

| NFR | Budget |
|---|---|
| NFR-01 | Cold interactive startup p95 ≤ 1.5s (model unloaded), input feedback ≤ 100ms |
| NFR-02 | Routing p95 ≤ 10ms (10 providers/100 total keys, exclude network/inference) |
| NFR-03 | First upstream delta to visible UI ≤ 100ms; no fake streaming |
| NFR-04 | ≥95% measured frames within display deadlines on reference workload |
| NFR-05 | Initial balanced local target ≥5 generated tokens/s on reference device, no OOM, record TTFT and energy |
| NFR-06 | Local cancel p95 ≤300ms where supported, no stale updates after ack |
| NFR-07 | No unexpected idle network requests, mic or app-held wake locks |
| NFR-08 | Investigate repeatable >10% energy/latency regression beyond noise vs M1 baseline |
| NFR-09 | Initial ARM64 shell download aim ≤30MB excluding ~491MB weights |
| NFR-10–13 | Privacy, reliability, native alignment and release tests pass |

These are proposed targets and release decision gates, not achieved performance claims. Adjust with recorded evidence, protect user content/answer quality and keep the best measured energy-latency tradeoff.

## 13. Build, tests and deployment

### 13.1 Development preflight

- Verify existing Flutter, Dart, Rust/Cargo, JDK, Gradle, Android SDK37, NDK/CMake, ADB, device access and Antigravity project environment. Install/configure only missing compatible tooling as authorized. Previous Windows inspection found java and adb on PATH, not Flutter/Dart/Cargo/rustc or the usual Android SDK directory; recheck actual build setup.
- Confirm source ownership/license, model asset revision and delivery route.
- Define application ID, signing/release account, test gateway fixtures, authorized credentials provided securely, user-controlled broker/report endpoint if relevant.
- Complete Stitch screen set and extract design tokens/assets; inspect actual exports before trusting fidelity. Design screenshots are references, not functional code.
- Choose minimum supported hardware and benchmark reference scenarios before optimization.

### 13.2 Test matrix

| Test group | Requirement trace | Cases |
|---|---|---|
| Vertical slice | FR-01–03, NFR-03 | Actual airplane-mode generation, delayed mock SSE, real authorized gateway, cancel before/after output |
| Routing | FR-04–06, NFR-02 | 0/1/10/100 keys; shared quota; manual/auto; disabled key; 429/cooldown; 401/403/404/5xx; no eligible candidate |
| Stream | FR-02, NFR-03/06 | UTF-8 split, multi-event SSE, malformed, usage, finish, partial, cancelled, non-stream response |
| Persistence | FR-07/08/15, NFR-11 | CRUD, migration, process death, duplicate request ID, delete and orphan cleanup, temporary disk assertions |
| Security | FR-09, NFR-10 | TLS error, wrong-origin redirect, malformed headers, secret scan, backup exclusions, no content logs |
| Model | FR-01/16, NFR-05–08 | Fresh installation offline, long context, wrong hash, low RAM/storage, thermal slowdown and unload |
| Accessibility | FR-18, NFR-04 | Phone/tablet, dark/light, font scaling, screen reader, keyboard, long labels, scroll jank |
| Attachment/voice | FR-10/12/19 | MIME mismatch, file not accessible, incompatible model, cancellation, mic denial/revoke, audio interruption/end |
| Playground | FR-11/13/20 | Capability mapping, unsupported effort, presets, bounded compare and usage |
| Safety/reporting | FR-17, NFR-13 | Local/cloud restricted-content checks, in-app report confirmation, successful/error/offline delivery |
| Release | NFR-09/12/13 | SDK37 older API support, arm64, 16 KB pages, signed AAB, install-time model, permission manifest, Play Protect enabled |

CI should check Rust formatting/lints/tests, Dart analysis/format/tests, build smoke, native shared lib alignment, dependency lockfiles, vulnerability/licensing scan, no committed secrets, integration fixtures and benchmark artifacts. Use actual release/profile builds for timing, never infer production latency from debug mode. Keep symbols separately, signing material outside Git.

### 13.3 Production distribution

Use signed AAB, ABI/density delivery, conventional optimized release and appropriate shrinking, no runtime downloaded native binaries. Inspect size via `flutter build appbundle --analyze-size`, measure actual user download and footprint, verify model pack initial offline availability. Check all .so files for 16 KB alignment and test on 16 KB target. Verify actual Play policy at submission: target SDK, privacy/Data safety, AI reporting, permissions, developer account, license notices and current native requirements. Internal testing → closed beta → pre-launch reports → staged production rollout. Observe Play Protect scan and resolve any verified findings through official process; no guarantee of warning-free approval. Provide rollback/update strategy via Play.

## 14. Implementation order and completion gates

| Milestone | Deliverable | Exit test |
|---|---|---|
| M0 | Toolchain/asset/license/design baseline | Document compatible versions, build empty ARM64 release, verify native alignment plan and model download hash |
| M1 | Minimal Flutter→Rust→mock/cloud stream and llama.cpp local inference | Real first token, cancel, airplane mode, timing/PSS/energy baseline, 16 KB feasibility |
| M2 | Chat, model picker, SQLite/vault, normal/temporary data | FR-01–03/07–09/16/18 automated and manual assertions |
| M3 | Multi-provider and keys, capability-aware routing | 10 keys/provider, eligible selection, shared quota, real streaming/error fixtures |
| M4 | Attachments, effort, playground, diagnostics/export | FR-10/11/13–15 acceptance, content/capability boundaries |
| M5 | Voice | FR-12 acceptance, microphone/resource lifecycle |
| M6 | Profiling and hardening | Paired baseline energy tests, privacy/security tests, safety/report submission, accessible UI |
| M7 | Signed beta | Device matrix, pre-launch report, release checklist, no unresolved critical issues |
| M8 | P2 enhancements / v1 rollout | Supported realtime/advanced features verified before showing as available |

Use milestone gates to guide Antigravity. A failed gate is a tracked engineering issue rather than a cue to stub a feature silently. Build the smallest end-to-end slice with the real entry points first. Avoid introducing speculative packages, service layers or optional dependencies that are not required by the current milestone. Keep the user-facing feature contracts intact.

## 15. Official and research references

- Android 17 SDK — https://developer.android.com/about/versions/17/setup-sdk
- 16 KB compatibility — https://developer.android.com/guide/practices/page-sizes
- Play on-device AI delivery (beta) — https://developer.android.com/google/play/on-device-ai
- Qwen official GGUF files — https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF/tree/main
- llama.cpp Android — https://github.com/ggml-org/llama.cpp/blob/master/docs/android.md
- llama.cpp benchmarks — https://github.com/ggml-org/llama.cpp/blob/master/tools/llama-bench/README.md
- Flutter performance — https://docs.flutter.dev/perf/best-practices
- Flutter app size — https://docs.flutter.dev/perf/app-size
- Android network optimization — https://developer.android.com/develop/connectivity/network-ops/network-access-optimization
- Android memory — https://developer.android.com/topic/performance/memory/manage-app-memory
- Android thermal API — https://developer.android.com/games/optimize/adpf/thermal
- Macrobenchmark metrics — https://developer.android.com/topic/performance/benchmarking/macrobenchmark-metrics
- Android Power Profiler — https://developer.android.com/studio/profile/power-profiler
- Android permission minimization — https://developer.android.com/privacy-and-security/minimize-permission-requests
- Play Device and Network Abuse — https://support.google.com/googleplay/android-developer/answer/16559646
- Play AI-generated content — https://support.google.com/googleplay/android-developer/answer/13985936
- Play User Data — https://support.google.com/googleplay/android-developer/answer/10144311
- API credential safety — https://help.openai.com/en/articles/5112595-best-practices-for-api-key-safety
- Play Protect — https://support.google.com/googleplay/answer/2812853/
- MELT mobile inference evaluation — https://arxiv.org/abs/2403.12844
- Mobile backend efficiency preprint — https://arxiv.org/abs/2607.05475

## 16. Current status and unresolved decisions

Planning documents and previous static code review are available. Actual Flutter project, runtime integration, external endpoint verification, signed APK/AAB, device benchmarks, Stitch design validation and Play review remain pending. Confirm source reuse rights, model delivery eligibility, SDK/NDK compatibility, physical hardware and reporting destination in M0/M1. Retain measurable evidence for each FR/NFR before marking complete.

