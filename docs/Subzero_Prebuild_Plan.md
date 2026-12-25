# Subzero — Pre-build specification and release roadmap
**Revision 2.1 • 17 December 2026 • Performance and energy engineering baseline**

## 1. Product contract

Subzero is an Android-first, Flutter AI playground. It opens to an offline text conversation with a bundled Qwen model, accepts user-configured cloud gateways and can operate without an app account. It offers responsive streaming chat, multiple keys per provider, model selection, capability-aware reasoning effort, attachments, temporary conversations, speech and advanced playground settings. The user controls what leaves the phone.

**Release definition:** a signed Android 17-targeted app that works in airplane mode immediately after a completed installation, supports 10 or more credentials per provider, genuinely streams supported responses, cancels work promptly, preserves user privacy, has an in-app report mechanism and meets measured device performance checks. The app will be visually distinct and follows the revised Jade/ivory design system.

A 491 MB model cannot fit inside a 20 MB installation. Measure app-shell download, model download, installed footprint and peak RAM separately. Offline chat is text-only in the initial release. Local voice is available only when suitable on-device speech recognition and TTS are installed. The app must explicitly show when cloud speech is used.

### Scope and priorities
| Priority | Scope |
|---|---|
| P0 — reliable core | Offline text model, streaming cloud chat, custom base URL, model capability catalog, 10+ keys/provider, manual/smart routing, cancellation, history, temporary chat, local storage, credential security, reporting, accessible UI |
| P1 — usable beta | Attachments, effort and playground controls, voice STT→LLM→TTS, import/export, usage and diagnostics, compatible provider adapters, adaptive layout |
| P2 — full release enhancement | Realtime speech-to-speech for providers that support it, comparison, conversation branching, folders, configurable presets, advanced routing, optional broker |
| Later | Fusion and agent pipelines, broader tools, retrieval, sync, larger offline models and additional formats. Preserve extension points without shipping unused runtime dependencies. |

## 2. Final architecture

```mermaid
flowchart TD
  UI["Flutter chat UI"] --> C["Dart conversation controller"]
  C --> DB["Drift / SQLite"]
  C --> N["Android platform services"]
  C --> BR["Typed Dart–Rust bridge"]
  BR --> R["Rust request and routing core"]
  R --> P["Cloud transport and adapters"]
  R --> L["Local inference adapter"]
  L --> Q["llama.cpp / bundled Qwen GGUF"]
  P --> G["Configured API gateways"]
  N --> V["Keystore-backed vault, audio, pickers"]
  N --> A["Android lifecycle and thermal signals"]
  C --> S["Privacy, consent and reporting UI"]
```

### Technology choices
| Layer | Selected approach |
|---|---|
| UI | Flutter stable, Dart, Material 3, Riverpod, GoRouter |
| Android | Target and compile SDK 37 subject to installed Flutter/AGP compatibility; proposed minSdk 29; arm64-v8a initial release |
| Native bridge | flutter_rust_bridge, async request handles and bounded event streams |
| Core | Rust library crate, Tokio bounded async runtime, reqwest/rustls, serde, typed errors |
| Local inference | llama.cpp native C/C++ runtime, packaged native library; Rust wrapper with narrowly scoped C ABI |
| Storage | Drift/SQLite as single source of truth; secure encrypted credentials via Android Keystore |
| Device features | Kotlin/Android platform channels where needed for native pickers, audio, memory and thermal monitoring |
| Build | Gradle/Android Gradle Plugin, Android SDK/NDK and CMake, Cargo, release AAB and reproducible test APK |
| Testing | Rust unit/integration fixtures, Flutter widget/integration tests, instrumented physical-device tests, profile/release builds |

One process, one shared network client per trust configuration, one bounded local inference worker, no localhost HTTP gateway, background server, bundled Ollama process or web dashboard. The Dart UI owns conversation persistence, attachments and lifecycle. The Rust core owns request planning, provider transport, health metrics and generation events. Secure Android storage is the authoritative key store. Rust receives the selected credential only when a request needs it and clears its short-lived references when finished where feasible. Do not persist credentials in Rust.

### Native bridge contract
- initialize(config snapshot), updateProviderCatalog(), listCapabilities(), validateProvider() and selectCandidate() use typed request/response values.
- generate(requestId, conversation, routing constraints, model options), cancel(requestId), releaseLocalModel(), updateThermalState() are asynchronous.
- Event stream uses request ID, monotonic sequence, type and payload. Types: queued, loadingModel, connecting, routeSelected, textDelta, toolDelta (if supported), usage, completed, cancelled, error.
- Pass batches of text to Dart, with backpressure and bounded buffers. Cancellation interrupts active HTTP reads or llama.cpp generation and prevents late events from altering another conversation.
- Avoid passing large attachment bytes repeatedly across the bridge. Use read-only file handles or private staged paths with scoped lifetime and size validation; never let untrusted model output select paths.
- Persist active normal-chat drafts and partial interrupted answers transactionally. Temporary chats bypass persistent stores, indexing, diagnostics and crash payloads.

## 3. CreamyRouter rectification
Static audit of the supplied v1.0.1 archive. Source contains useful routing ideas but is a desktop/server modular monolith. The archive has no visible LICENSE file and Cargo.toml has no license declaration. Verify permission or applicable upstream license before copying or redistributing its code. If permission is unavailable, implement documented behavior independently. This does not block architecture design or prototype work.

| Existing component | Action | New implementation |
|---|---|---|
| main.rs / api.rs / Axum | Omit from app | In-process typed library entry points; no open port or permissive CORS |
| router.rs / telemetry.rs | Port permitted concepts | Ranked candidate selection, provider/key/model health, bounded attempts, monotonic timers |
| providers/openai_compat.rs | Replace streaming path | Upstream SSE incremental parser, true TTFT on first delta, structured usage and finish status |
| providers/genai_rest.rs | Extend carefully | Gemini native protocol and capability-aware multimodal mapping; avoid keys in URLs/logs where headers supported |
| protocols.rs | Replace server translators | Native outgoing OpenAI Chat, Responses, Anthropic Messages, Gemini adapters where needed; normalize events |
| config.rs | Redesign | Validated provider records and individual credential IDs, no comma-delimited secret storage |
| security.rs | Replace vault | Android Keystore-backed encryption, backup exclusions, no adjacent plaintext master key |
| response cache | Disabled by default | No cross-session semantic cache; opt-in exact per-conversation cache later, scope by provider/model/settings/attachments and privacy mode |
| telemetry.rs | Redesign | Aggregate operational metrics only; remove prompt/response previews, bounded logs, actual rate/cost data where available |
| ollama_manager.rs | Omit daemon | Lightweight deterministic classification; optional local classifier only after benchmark. Use Qwen for user-requested offline chat, not every cloud request |
| compression.rs / agent_guard.rs | Opt-in only | No silent text truncation, redaction or image loss; explicitly manage context with user control |
| combos.rs / agent.rs / a2a_mcp.rs | Defer | Later allowlisted tools, consent for external actions, bounded steps; no arbitrary shell, install, private-network scan or delegated proxy |
| web/app.js | Replace | Native Flutter screens, no 10-second polling |
| JSON persistence | Replace | Transactional SQLite and app-private attachments; no synchronous JSON writes on request critical path |

Known defects motivating the changes: chat_completions_handler and the OpenAI adapter force stream false, then the handler sends completed text as chunks. Existing request/response preview fields contain user content and response cache writes JSON on disk. Current server allows any CORS origin. These are observed source behaviors, not mobile runtime test results.

## 4. Routing and provider behavior

Treat provider and credential pools as separate concepts. Ten keys may share an account or quota project. Do not use key rotation to bypass service limits or terms. Configure shared quota groups, respecting both per-key and shared limits. Each key is a distinct encrypted item, with ID, label, enabled state, last error, cooldown and quota metadata.

```mermaid
flowchart TD
  A["Request"] --> B["Check capabilities and privacy"]
  B --> C{"Local or cloud?"}
  C -->|Local| D["Qwen inference"]
  C -->|Cloud| E["Eligible configured gateways"]
  E --> F["Health, quotas and candidate ranking"]
  F --> G["Acquire eligible key"]
  G --> H["Start true stream"]
  H --> I{"Response started?"}
  I -->|Success| J["Stream and record usage"]
  I -->|Error before first delta| K["Classify failure"]
  K --> L{"Permitted bounded retry?"}
  L -->|Yes| F
  L -->|No| M["Actionable error"]
```

User-selected model and provider are binding. Auto routing ranks compatible enabled candidates by health, priority, known latency, cost and context. Start with manual, priority, round robin, least busy and smart; add additional strategies through the same interface when tested. Keep request constraints immutable. Default same-provider fallback; cross-provider fallback only among explicitly approved destinations, and local-only content never goes online automatically. No silent downgrade from a vision or audio model to Qwen.

Error behavior:
- 400: expose invalid option or payload; do not indiscriminately retry. Model-specific unsupported/404 errors may temporarily exclude that model.
- 401/403: distinguish invalid credentials, forbidden model, quota or account restriction; disable invalid key until corrected.
- 429: honor Retry-After and documented shared quota, show cooldown.
- 502/503/504 and transient network failures: bounded exponential backoff with jitter, at most two total retries before first output (configurable within safe bounds). If acceptance/billing is ambiguous, let user retry rather than automatically duplicate a potentially billable request.
- After any output: never mix providers or automatically replay; preserve partial response and offer retry/continue.
- Cancelling closes the stream and local computation, but a remote provider may have processed or billed the request already.
- Account/budget caps are estimates unless provider returns authoritative usage; never imply exact cost. Avoid probing every key in the background.

Model catalog fields include provider ID, model ID, context limit, max output, text/vision/audio/document/tools/streaming capability, accepted effort values, compatible generation options, pricing provenance, and explicitly configured overrides. Manual catalog and explicit connection tests support custom gateways without model listing APIs. Capability-dependent controls are disabled with an actionable reason or hidden when unsupported.

## 5. On-device inference and packaging

Default Qwen2.5-0.5B-Instruct Q4_K_M official GGUF, 491 MB, advertised Apache-2.0 license. Pin source revision, record license and NOTICE if required, verify checksum before packaging, and verify the release artifact itself. Default model data file SHA-256 from the official source at review time is 74a4da8c9fdbcd15bd1f6d01d621410d31c6fc00986f5eb687824e7b93d7a9db. Confirm against the exact pinned revision at build time.

### Local execution profiles (starting values, tune on hardware)
| Setting | Battery saver | Balanced (default) | Performance |
|---|---:|---:|---:|
| Context | 1,024 | 2,048 | 4,096 max initial |
| Output cap | 128 | 256 | 512 |
| CPU threads | 1–2 | 2–4 | Device-specific, bounded |
| Concurrent generations | 1 | 1 | 1 |
| Thermal behavior | Reduce workload early | Reduce workload when needed | Respect thermal/system signals |

Load only when the first local request is submitted. Use mmap where runtime can access a suitable file; avoid a second full model copy where possible. If assets require extraction, use verified atomic staging, check space and retain one stable accessible copy. Never unpack into public storage. Release model context under memory pressure, on thermal limits or after an experimentally tuned idle interval. Stop on lifecycle events unless there is an explicitly supported active voice session. No permanent wake lock. Run CPU inference on a dedicated worker, not UI thread. Benchmark optional GPU/NPU acceleration on target hardware before enabling it. Do not claim this small model matches frontier inference quality.

Packaging routes:
- Play release: evaluate install-time AI pack (beta) or supported install-time asset delivery, confirm console eligibility, size and first-launch file access. Do not rely on fast-follow or on-demand delivery for first-launch offline availability.
- Sideload testing: signed ARM64 APK or installable split package with the bundled model; test installation and airplane mode. Separate shell-only developer builds may use a fixture model or provisioned model and must be labeled as such.
- Native libraries ship with app and are updated through approved distribution. Model data is not executable code. Verify package integrity, no dynamic native downloads.

## 6. Storage, privacy and data boundaries

Schema: providers, credential_refs, quota_groups, models, conversations, messages, message_attachments, local_model_manifest, presets, usage_events, routing_health, user_settings. Use migrations, foreign keys, stable IDs, private app storage, bounded attachment sizes and paged history. Credentials use opaque vault references. Do not include API keys in regular exports, logs or backups. Optional explicit encrypted credential export requires a separately designed recovery flow; avoid it in MVP. Use secure deletion best effort and communicate limits on flash storage. Validate migration and process-death recovery.

Normal chats save encrypted or sandbox-protected content as appropriate for the threat model, respecting backup exclusions and retention settings. Design optional chat encryption with a Keystore-protected database key if threat model requires it. Do not market unverified encryption claims. Clear history, remove attachments and reset keys must operate correctly independently.

Temporary chat: only in memory, no local history, search index, cache, analytics content, automatic title API call, backups or automatic memory. Any required disk staging for picked files is private, short-lived and removed at end or next startup; don't promise deletion of original user file. Network provider retention still applies. Use storage opt-out where supported, and never describe it as a guarantee of zero retention. Local chat may be moved to cloud only after a destination-specific consent prompt.

## 7. Security and Play distribution

| Threat | Required mitigation |
|---|---|
| Credential leakage | Keystore-generated encryption key, authenticated encryption, app-private storage, no secrets in logs/URLs/exports/backups; minimal in-memory lifetime |
| Host changes and redirects | Validate canonical URL including scheme, port, userinfo and origin; HTTPS default, valid certificate chain, disable or constrain redirects, never forward Authorization on origin change |
| Custom headers | Explicit user configuration, forbid conflicting hop-by-hop and malformed headers, do not let model/tool output write them |
| Unauthorized network access | Distinguish explicit user-configured LAN gateway from model-controlled fetches; no unrestricted model-controlled network; block private/link-local/DNS rebinding and redirects for any later fetch tool |
| Reverse engineering | No developer-owned long-lived secrets in APK; use scoped user credentials where provider allows; optional user-controlled broker/session tokens for server-only keys |
| Prompt/tool injection | Treat attachments and model text as untrusted; no execution from generated text. Allowlisted capabilities and confirmation for sensitive actions when tools are implemented |
| Malformed files/model data | Bound sizes, content sniffing, archive expansion limits, parser updates, signed/pinned model assets and checksums |
| Excessive permissions | INTERNET and network state as needed; RECORD_AUDIO only for voice; native photo/document picker; camera permission only if using custom in-app camera. Avoid broad files, accessibility service, overlay, SMS, contacts, install packages, battery exemption |
| Voice privacy | Explicit start, visible mic/session state; stop resources on end, handle permission revocation/audio focus; declare appropriate foreground service only for active supported background voice |
| Insecure supply chain | Verify licenses and provenance, pin dependencies and lockfiles, inspect SDKs, vulnerability scan and SBOM, no external native executable downloads or self-updaters |
| AI content | Provider-independent safety controls for local and remote models, restrict unsafe generation, evaluate prompt injection and adversarial examples, visible Report response action with a working developer report flow |
| Data disclosures | Privacy policy, Play Data safety declarations aligned with actual traffic, third-party gateway and speech disclosure, explicit report content preview/consent, deletion controls |

A reporting interface must actually send a report to a developer-operated endpoint or approved reporting destination from inside the app. It may use a minimal separate HTTPS report service with user-selected content and no API credentials or unrelated conversation. This service is outside the inference path. Offline reports can remain explicitly pending and be submitted only when the user elects to send them; don't silently store temporary conversation content. Provide abuse handling and security contact. Local Qwen safety must be validated; prompt instructions alone are insufficient. Use pragmatic input/output checks and provider safety signals, test for restricted output and adapt controls before release.

Play Protect checks installation and ongoing behaviour. Clean signing, review and security reduce risk; approval and false-positive-free operation cannot be guaranteed. Use Play Console internal testing and pre-launch reports with Play Protect enabled. Check current target SDK, AI content policy, Data safety, native ABI/16 KB alignment and permission declarations as part of release. Do not bypass Play Protect or disable system optimizations.

## 8. Frontend and user experience

Preserve existing 16-screen design brief, with all screens and meaningful states generated in Stitch. Implement reusable Flutter widgets sufficient for design fidelity; use native picker/permission flows, adaptive layouts and clear model provenance.

Add the following to the final Stitch design:
1. Local model installed, loading, unavailable, low memory and thermal slowdown; accurate separate storage/download figures and performance mode controls.
2. Show local/cloud destination, provider and selected model in each answer. Confirm cross-provider fallback or local-to-cloud transfer.
3. Credential statuses and quota groups, connection validation errors, expiry and revoked keys.
4. Genuine streaming, Stop, partial response preserved, retry and no automatic replay after output.
5. First-use mic disclosure, permission denied, STT/TTS unavailable, listening/speaking/interrupt/end session.
6. Attachment destination and capability mismatch, file too large, processing, cancellation and retry.
7. Temporary chat indicator and cleanup notice, external retention disclosure, content-report preview and confirmation.
8. Model limits and supported effort values, no fictional telemetry or guaranteed latency.
9. Privacy settings with export/deletion controls, reporting help and transparent data use.

Use the refined jade/ivory visual tokens, restrained native motion, contrast, 48dp touch targets, scalable text, screen-reader semantics, adaptive phone/tablet UI. Keep chat primary, advanced technical controls secondary. Flutter release/profile builds must be used for performance measurement.

## 9. Voice and attachments

Voice MVP: push-to-talk, Android speech recognition when available (on-device only if supported and confirmed), selected text model, TextToSpeech. Streaming remote voice needs a dedicated transport adapter, short-lived credentials where required, audio focus, echo control, interruption and packet loss handling. No continuous mic monitoring. Don't silently move audio to a cloud STT engine. Cloud and local speech capabilities are displayed independently from text model.

Attachments MVP: images, plain text, code, PDFs with text extraction when justified, using system pickers. Direct provider multimodal uploads only if capability and user-approved route allow. Handle image resolution, EXIF removal option, document size, MIME mismatch, max context, inaccessible or stale URI, scan-only PDFs, cancellation and cleanup. Stream or chunk large inputs. Later DOCX/XLSX/PPTX, OCR and video support should be measured and implemented as bounded parsers. Never silently truncate or substitute content.

## 10. Performance and reliability acceptance criteria

### 10.1 Optimization contract

Optimize time to first useful output, sustained responsiveness, energy per completed task and idle battery drain together. Select the configuration that offers the best measured energy efficiency while meeting latency, answer quality, privacy, and memory constraints. Maximum CPU utilization or tokens per second alone is not a release criterion. A slower run that keeps the screen and processor active longer can consume more total energy.

Evidence: MELTing point (arXiv:2403.12844) reports substantial device/framework heterogeneity, memory-bound inference and quantization's accuracy cost. A later preprint, Is Your NPU Ready for LLMs? (arXiv:2607.05475), reports differing CPU/GPU/NPU efficiency between prompt prefill and decoding for the configurations tested. These results motivate benchmarking on actual Android devices, not assuming a GPU/NPU or CPU always wins. Sources and official developer documentation are listed at the end of this specification.

| User setting | Battery saver | Balanced (default) | Performance |
|---|---|---|---|
| Local profile | 1,024-token context; 128 output cap | 2,048; 256 | 4,096; 512 |
| Local scheduling | Small bounded workload, reduced threads | Best measured energy/latency tradeoff | Best sustainable throughput within thermal limits |
| Cloud generation | Honor selected model and effort; disable unsolicited parallel requests | Honor selected model and effort | Honor selected model; parallel comparison only by explicit user action |
| Rendering | Coalesce deltas up to 50–100 ms after immediate first delta | 33–50 ms | Up to frame cadence when measured worthwhile |
| Model retention | Release after turn/short idle if tests support it | Short warm idle window | Retain briefly while actively used |
| Attachments | Efficient bounded preprocessing with quality-preserving settings | Standard quality and limits | Same unless user chooses higher quality |
| Voice | Push-to-talk by default | Push-to-talk; realtime on request | Realtime on request |

User-selected model, effort, output limit, privacy and network destination remain binding. Profiles provide initial defaults and device resource limits; they must never silently truncate content, lower model quality, switch providers or upload a local conversation. Explain when a thermal or memory limit requires a change and let the user continue or stop. Respect Android system Battery Saver automatically within these constraints. Keep high performance sustainable, not a permanent all-core boost.

### 10.2 Idle and lifecycle policy

```mermaid
stateDiagram-v2
    [*] --> Idle
    Idle --> ActiveCloud: User sends cloud request
    Idle --> LoadingLocal: User sends local request
    LoadingLocal --> ActiveLocal: Model ready
    ActiveCloud --> Idle: Complete or cancel
    ActiveLocal --> WarmLocal: Complete
    WarmLocal --> ActiveLocal: Same local session resumes
    WarmLocal --> Idle: Timeout or memory pressure
    ActiveLocal --> WarmLocal: Cancel
    Idle --> Voice: User starts voice
    Voice --> Idle: End session
    Idle --> Background: App hidden
    WarmLocal --> Background: App hidden
    Background --> Idle: App returns
```

- Idle means no application-generated polling, recurring health checks, classifier inference, background audio, animation ticks, telemetry uploads, keepalive pings or held wake locks. Android controls process scheduling and cached state.
- Initialization is tiered. Render shell and load minimal settings first, receive user input immediately, then load bounded recent history. Initialize Rust transport on first request and load llama.cpp/model only on a local request. Do not run model discovery, model warm-up, benchmark or classifier automatically at app startup.
- On ordinary UI backgrounding, cancel or safely pause local work, release expensive rendering/audio allocations and flush completed normal-chat writes. Show interruption state on resume. Cloud streaming background continuation, if supported later, needs explicit user-visible controls; no indefinite background generation. On TRIM_MEMORY_UI_HIDDEN / TRIM_MEMORY_BACKGROUND release reconstructible resources and local state when safe. Android 14+ does not reliably deliver the older trim levels.
- Use lifecycle, connectivity and power/thermal callbacks instead of periodic queries. A short idle-unload timer may exist only while a local model is resident and is cancelled when released or reused. As a starting test grid compare 0/15/30/60 seconds for warm reuse between turns; choose by energy per multi-turn workload and peak RAM, not a fixed timeout for all devices.
- Do not request exemption from Doze, force permanent foreground service or hold partial wake locks as a shortcut. Voice session service, if needed, runs only during the user-authorized active session and stops immediately after end/cancel.

### 10.3 Local inference implementation

**Baseline:** official 491 MB Qwen2.5-0.5B-Instruct Q4_K_M, llama.cpp CPU fallback with runtime Arm feature detection. Use the Android-supported NDK toolchain and architecture-specific kernels selected safely at runtime (for example NEON, dotprod, i8mm, optionally KleidiAI-compatible kernels). Do not compile a single ARMv9-only binary for every ARM64 device. Test 4 KB and 16 KB page-size compatibility for every loaded .so library.

1. Quantization: keep Q4_K_M as initial quality baseline. Official Q4_0 is 429 MB and Q3_K_M is 432 MB; test only on a development device as alternatives without shipping duplicate weights. Compare quality on short writing, explanations, extraction, multilingual prompts and safety tests, as well as energy and latency. Do not change the default merely because a file is smaller.
2. Keep one model instance per process, one active local generation, no concurrent classifier, no resident second draft model. Use mmap when backing file permits, avoid duplicate full buffers and avoid mlock by default. Reuse preallocated bounded decode/scratch buffers where safe, on the inference worker.
3. Benchmark prompt prefill and token decode separately. Start with decode threads 1/2/4 and prefill threads 2/4, batch 64/128/256 and microbatch within the selected batch. The independent thread counts let prefill exploit parallelism while decoding avoids needless memory contention. Allow normal Android scheduler placement; no forced realtime priorities or hard-coded big-core affinity. Compare blocking/low-poll waits with default worker polling under latency tests.
4. Use the exact model chat template and tokenizer. Count available context before generation, reserve output space and validate system instructions and attachment budgets. Reuse the in-memory KV cache for exact unchanged prompt prefixes in the same local conversation; invalidate on edit, model/template/system prompt change, temporary session end, unrelated session, context overflow or cache identity mismatch. Never save temporary KV state to disk. For unrelated active chats, keep a single bounded context; recompute as needed. Explicitly offer shorter context or a new session when needed.
5. Begin with supported default KV precision. Benchmark supported lower-precision KV formats and attention kernels only after measuring default on-device PSS and correctness. Lower precision must pass output quality and stability checks. Avoid speculative decoding, continuous multi-model inference and GPU/NPU runtime dependencies initially.
6. Thermal controller uses Android thermal-status callbacks and power-save state. At moderate thermal status, cap next-stage batch/thread selection if possible. At severe or higher, safely reduce workload or pause/cancel with a visible explanation and preserved draft/partial output, and resume only when allowed by user and device state. Use hysteresis, no rapid profile oscillation. Do not edit live context or thread structures unsafely. Use available memory and model allocation failure to reduce next-request context safely; user choice is required when input would be omitted. Never override Android scheduler or thermal protection.
7. For optional Vulkan/GPU/NPU paths, require a compatible backend, model format, driver and native packaging. Benchmark both prefill and decode and entire request, including initialization, transfers, memory and energy. Offer an optional acceleration backend only when it improves the measured Pareto tradeoff on supported device classes. A slower or less stable backend falls back to CPU. No runtime executable downloads.

### 10.4 Cloud transport and routing

- Use one long-lived reqwest client per distinct trust configuration, rustls, connection reuse with sensible idle eviction, HTTP/2 when negotiated. Do not force HTTP/3 or long-lived sockets without measured benefit; let provider protocol determine transport. No active idle connection keepalive traffic.
- Use ConnectivityManager/network callbacks from Android via bridge and a monotonic clock for cooldowns. Check availability on user send. Never ping every API key, base URL or model to establish health. Rank current known health, quota and request capability on demand. Cache catalog metadata in memory and persistent local storage; refresh explicitly or on bounded, user-initiated stale-catalog operations. Do not run Qwen merely to classify cloud prompts.
- Acquire an eligible credential by reference. Cache provider/model indexes, reduce object cloning, keep locks short and never hold network I/O inside a global lock. Use bounded in-flight concurrency, default one generation per active chat and a small global limit. Treat parallel playground comparison as an intentional, cost- and energy-visible activity.
- Stream directly through SSE/non-SSE protocol parser, keep UTF-8 boundaries and tool-call fragments, count delta arrival time with monotonic clock. Flush first meaningful delta to UI immediately, then coalesce subsequent deltas on a bounded buffer and batch interval. Flush completion and errors immediately. Backpressure consumers; do not drop content.
- Retries consume radio and may duplicate billing. Honor Retry-After, avoid immediate thundering herds, restrict retries as in section 4. No offline continuous retries. No automatic cross-provider fallback without user-defined consent. Do not send secondary requests for auto-generated chat titles, suggestions or analytics by default; generate local deterministic titles from initial user text.
- Minimize request context by selecting relevant history within explicit user limits. Use provider-native prompt caching or state references only where semantics, privacy and costs are documented; avoid silently dropping earlier turns. No shared semantic response cache.
- Compress images to provider-appropriate resolution with user-visible quality and size, keeping OCR screenshots legible. Prefer streaming or multipart upload when supported; avoid repeated Base64 strings and duplicate payload buffers. Let network-dependent optional updates wait for user action/unmetered network, never queue silent uploads from temporary chats.

### 10.5 Flutter rendering, database and bridge efficiency

- Use ListView.builder or SliverList, stable keys and paged history, not eager rendering of every message. Cache completed message view models and parse results; parse streaming Markdown incrementally where practical, or render a bounded plain-text tail while accumulating stable Markdown blocks. Avoid reparsing the complete transcript every token. Finalize rich rendering on completed turn; preserve copy, accessibility and code output.
- Riverpod state selectors scope updates to the composer, active message, or status row. Stable const widgets for static pieces, narrow build methods, no disk/network work in build(). Use StringBuffer/bounded builder or equivalent for streaming deltas, avoid quadratic full-text copies. FlutterDevTools UI/raster frame analysis determines repaint boundaries; use RepaintBoundary selectively because extra layers also cost memory.
- Native event bridge retains request IDs and pushes small batched events. Avoid high-frequency FFI callbacks per byte/token, unnecessary JSON serialization across layers and copies of full conversation on every update. Run CPU-heavy tokenization, file parsing, image work, database migrations and native inference away from the main UI isolate/thread. Use worker isolate only for sufficiently heavy Dart work, and reuse workers where measured appropriate.
- Default to simple opaque layers, efficient shape drawing and state-driven motion. Avoid saveLayer-heavy effects, large blurs, continual waveform rendering, shader-heavy backgrounds and unnecessary clipping. Allow dark theme as an optional OLED display benefit, without promising savings on every display or overriding user preference. Do not force a display refresh rate.
- Drift/SQLite transactions checkpoint completed messages and bounded partial progress. Batch persistent writes at an appropriate interval (start at one to two seconds for active normal-chat generation, plus final flush), not per token. The final response and cancellation state persist exactly once. Use indexes on conversation and message order, pagination, DB worker/isolate, small cache budgets and measured WAL maintenance. No synchronous JSON writes or content previews on the response hot path.
- Thumbnail decode at display resolution, bounded image cache, stream oversized inputs and release transient buffers. Measure total and private PSS, not only Dart heap or mapped model file bytes. Keep memory bounded in a 100-message and 10,000-message long-scroll case and release UI resources when hidden.

### 10.6 Voice and file pipelines

- Push-to-talk is the default and only starts the microphone after an explicit action. Use Android speech/TTS capabilities when supported. For realtime, keep the codec/sample rate supplied by the actual speech transport and avoid repeated resampling. Reuse bounded audio buffers, use voice activity detection and silence suppression where supported, pause output on interruption, and release recorder/player/audio focus/socket on end or permission revocation. Render waveform from low-rate aggregated audio levels only while visible and active.
- Never record, transcribe or run a local model continuously when voice is idle. Treat an active voice session as an explicitly requested feature with power cost. Avoid bundling a second STT/TTS inference model in the baseline app. Implement low-latency native audio APIs only after profiling the standard Android audio path.
- File preprocessing is a cancellable bounded worker. Avoid converting whole PDF/video into bitmaps, extract relevant text with limits, show progress and destination. OCR, large archive parsing, video extraction and optional parsers stay off the UI thread and are demand-loaded; user may cancel at any processing stage. Do not duplicate files if a securely scoped URI/handle can be consumed directly.

### 10.7 Build and delivery efficiency

Use Flutter release AOT and standard optimized native release settings (bounded Cargo release/LTO optimization where size and runtime tests justify it). Keep symbol files separately for debugging and crash analysis; do not ship developer logs or test models. Use AAB ABI/density splits, strip unused native symbols, remove unused dependencies, enable normal Android shrinking where supported and test required reflection/plugin rules. Measure `flutter build appbundle --analyze-size` before and after each major module. Test install-time model data delivery and avoid keeping a compressed and extracted model copy if feasible. Keep the offline-first install contract. Defer optional expensive modules only when there is a real size/startup saving and the installed app's feature behavior remains clear.

Profile and tune Android ART startup paths with Baseline Profiles when applicable to Android host/plugin code; Flutter Dart is already release AOT compiled and Rust/llama.cpp native code requires independent optimization. Use startup traces to remove unnecessary initialization instead of relying on compilation settings alone.

### 10.8 Reproducible benchmark protocol

Hardware matrix: at least one 4 GB entry-level ARM64 phone if supported, one representative 6–8 GB midrange phone, and one flagship with modern acceleration features. Include an Android 17 device plus older supported Android versions. Record SoC, ABI, RAM, thermal state, OS, display refresh, model/revision, runtime version, quantization and profile. 16 KB emulator/device validates compatibility; physical devices validate energy.

Measure paired variants on the same phone with fixed screen brightness, refresh rate, network transport, foreground state, model settings, prompt, storage and room temperature. Test charger disconnected for battery-drain measurements. Run at least five repeated trials per configuration where practical and report median and tail distributions with clear sample sizes. Separate cold model loading, warm prompt prefill, steady decode, entire task, and screen/radio baseline. Test long sessions (10–15 minutes) for throttling. Reset or cool the device between variants. Use representative quality checks and natural completions; use a fixed output-token count for throughput and energy comparisons. Do not claim precise per-app energy from system-wide power-rail APIs.

| Scenario | Test workload | Record |
|---|---|---|
| Idle | 8 hours background with no active voice or request, same app/device control run and conditions | Network requests, wake locks, jobs, baseline-subtracted battery drain; any unexplained activity fails |
| Cold start | Fresh process to interactive composer and first local render (separate) | Startup p50/p95, Dart/native memory, first-token time |
| Cloud | Same deterministic mock SSE and live gateway, Wi-Fi plus mobile data | TTFT upstream vs UI, total duration, bytes, TLS reuse, frame timings, energy per completed request |
| Routing | 1/10/100 keys with healthy, cooldown and unavailable combinations | p95 overhead, allocation, number of attempts, no unsolicited health traffic |
| Local engine | `llama-bench` prompt 128/512/1024 and generation 128/256 tokens, thread/batch grid and context depth | Prefill t/s, decode t/s, peak PSS, energy per generated token and latency |
| Local multi-turn | 5 turns with reusable exact prefixes, profile/timeout variants | Reused prefix tokens, KV size, context correctness, energy per conversation |
| Local sustained | 10–15 minutes repeated fixed workload, adaptive thermal settings | Sustained t/s, time to thermal slowdown, pause recovery, total energy |
| Voice | 5 minutes real speech with scripted pauses and interruptions | Mic/session uptime, audio dropouts, end-to-end latency, energy, resource release |
| Attachments | Representative image, text PDF, invalid/large file and cancellation | Memory peak, upload bytes, preprocessing time and energy |
| UI/storage | 100 visible/inactive messages, long chat history, fast scroll, streamed Markdown | User input latency, frame deadlines, DB writes, PSS, no data loss |

Use `llama-bench -m model.gguf -t 1,2,4 -p 128,512 -n 128,256 -r 5` as a developer benchmark seed; use the pinned runtime version's supported flags to sweep batch and context separately. llama-bench excludes tokenizer/sampling time, so also measure actual end-to-end app requests. Use Flutter DevTools profile mode, Android Macrobenchmark FrameTiming/StartupTiming, Jetpack Microbenchmark or Rust timing for isolated hot paths, Perfetto, Android Power Profiler/ODPM and Macrobenchmark PowerMetric only where supported, with external power meter if available. System-wide rails need matched baseline runs. On devices without rail support, use longer repeatable workloads and battery/meter estimates, with observed uncertainty rather than false precision. Store raw traces and report only aggregate metrics without credentials, prompts or user files.

Energy calculation: if a power meter or supported rail measure reports joules, report J per completed request and J per generated token (total and incremental above a matched baseline). For total energy E in joules, mWh = E / 3.6. A 128-token run at 60 J uses 16.67 mWh, or 0.469 J/token, as a calculation example only, not measured Subzero performance. Choose a profile based on J/task, output quality, TTFT and sustained throughput together.

### 10.9 Regression gates and ownership

Establish baseline immediately after Phase 1 vertical slice. Each subsequent milestone must re-run critical benchmarks. Fail a release for unexpected idle polling, unintended held mic/wake lock, repeatable OOM, data loss, broken cancellation, thermal lockup, invalid model output after optimization, or any new critical security defect. Investigate any repeatable >10% energy/latency regression on the same scenario beyond measurement noise, and keep previously met frame/latency budgets. Treat these as proposed engineering gates to adjust transparently after baseline measurement. Track device-specific results and release changes; never advertise measured savings from a different device or comparison.

Proposed budgets measured after release/profile installation on a reference ARM64 device with 6–8 GB RAM, plus a 4 GB device if supported. All values below are targets, not benchmarks. Test separately at 60 and 120 Hz where available and report percentiles, model profile and thermal conditions.

| Metric | Initial target / verification |
|---|---|
| Cold UI startup, model unloaded | p95 ≤ 1.5 s on reference device |
| Cloud routing internal overhead | p95 ≤ 10 ms for 10 providers / 100 total keys, excluding network |
| First UI feedback | ≤ 100 ms after send |
| Cloud TTFT overhead | ≤ 100 ms after first upstream delta arrival |
| Streaming UI | Batch updates ~33–50 ms, ≥95% frames within refresh interval on reference workload |
| Cancel | Local stop p95 ≤ 300 ms where supported; no stale events after acknowledgement |
| App-shell compressed download | Start ≤ 30 MB arm64 excluding model; measure actual build, tune dependencies |
| Offline model storage | ~491 MB weights alone; document installed size and temporary extraction space |
| Peak RAM | Measure private/total PSS separately for cloud chat and local inference; no OOM on supported reference phone, adaptive context on 4 GB |
| Local throughput | Record first-token time, tokens/sec, thermal change and peak RAM; proposed balanced reference target ≥ 5 tokens/sec, validate before promising |
| Idle battery | No recurring cloud requests, no idle wake locks, no continuous mic, no model loaded unnecessarily; 8-hour comparative idle test |
| Active energy | Measure mWh or battery drain per fixed tokens and voice interval on identical hardware; choose profile by throughput, temperature and energy |
| Regression | Investigate repeatable >10% increase in J/task or latency beyond noise against the Phase 1 baseline; keep output quality and frame deadlines |
| Storage consistency | No corrupt DB or duplicated message after cancellation/process death/migration |
| Privacy | Zero API secrets in logs or backups; zero persisted temporary content after cleanup |

Use Android Studio Profiler, Perfetto, Flutter DevTools, Android thermal status/headroom when supported, adb dumpsys batterystats, device accessibility and Play pre-launch testing. Use release builds, fixed workloads, repeated runs and baseline comparisons. Avoid unsupported numerical guarantees.

## 11. Test matrix and release gates

| Test area | Minimum cases |
|---|---|
| Provider routing | 0/1/10/100 keys, multiple quota groups, unsupported capability, weighted/manual/auto, all unavailable, 429 Retry-After, 401, 403, 404, transient server error |
| Streaming | Split UTF-8/SSE chunks, empty delta, multi-event packet, usage, disconnect, malformed JSON; cancellation before/after first delta; no fake stream |
| Concurrency | Concurrent cloud requests, bounded worker pool, race with key edit/remove, cancel and navigate, retry budget reset, app suspend |
| Offline | Fresh install airplane mode without key, cold and warm model, long prompt, low RAM/storage, thermal slowdown, process death, model checksum/version mismatch |
| Privacy | Normal history recovery, temporary mode disk/log assertions, deletion, backups, attachments and explicit cloud switch |
| Security | Redirect credential isolation, URL validation, TLS errors, malformed headers, parser/attachment limits, untrusted tool output, dependency/secret scan |
| Accessibility/UI | 360/393/430dp, landscape, tablet/foldable, larger font, screen reader, keyboard, contrast, dark mode, permissions, recovery |
| Voice | Permission denial/revocation, mute, interrupt, audio focus, Bluetooth, calls, airplane mode, session end, cloud disclosure |
| Android release | SDK37 behavior, older minSdk device, arm64 ABI, 4 KB and 16 KB page-size devices, signed AAB/APK, offline delivery, background restrictions |
| AI content | Local and cloud prohibited-content tests, report action in all chats, report submission, offline report behavior and developer triage |

Before Play production rollout: review actual merged manifest, transitive SDKs and permissions, network captures, Data safety form, privacy policy, reporting acceptance, license notices, native symbols/16 KB alignment, app signing, internal test scan, pre-launch crashes/ANRs and performance. Complete Play Console checklist and use gradual rollout with a rollback plan. Do not claim Play Protect clearance until observed.

## 12. Development sequence and gates

Assume one developer working part-time. The 12–16 week beta sequence is a proposal; real-world device tests, toolchain setup, provider API access and Play review may extend it.

| Phase | Calendar estimate | Deliverable and exit criteria |
|---|---|---|
| 0 — preflight | Week 1 | Confirm project ownership/licensing, install Flutter/Rust/SDK/NDK into authorized environment, verify Android 17 and 16 KB compatibility, choose physical test devices, complete Stitch screen set; baseline acceptance spec |
| 1 — vertical slice | Weeks 2–3 | Flutter → Rust → mock delayed token stream and Flutter → llama.cpp → Qwen actual airplane-mode tokens. Cancel, measure startup, RAM, native alignment, prefill/decode, sustained thermals and energy per task. Establish benchmark baseline and compare thread/batch profiles. Resolve packaging before scaling UI |
| 2 — chat foundation | Weeks 4–5 | Chat, model selector, SQLite migrations, encrypted keys, temporary chat, dark/light theme, interruption handling |
| 3 — providers and routing | Weeks 6–7 | OpenAI-compatible first, direct Anthropic/Gemini/Responses adapters by compatibility; 10-key pools, shared quotas, true SSE, tests and routing trace |
| 4 — multimodal and playground | Weeks 8–9 | Images/text/PDF selection, capability-aware parameters and effort, presets, usage metrics, permission and failure states |
| 5 — voice | Weeks 10–11 | STT→LLM→TTS, mic/audio lifecycle, consent, offline capability; realtime adapter only after stable vertical slice |
| 6 — security and optimization | Weeks 12–13 | Threat-model review, safety/reporting path, no-content telemetry, paired energy/thermal benchmarks vs Phase 1, optimize UI and dependencies, accessibility, verify adaptive profiles and idle silence |
| 7 — beta and release preparation | Weeks 14–16 | Signed AAB, internal/closed testing, privacy and Data safety, pre-launch reports, Play Protect observed checks, device matrix, bug fixes |
| 8 — v1 production | After beta | Realtime voice when validated, remaining P2 functionality, staged rollout, investigate issues, release updates through Play |

### Development repository layout
```text
flux-ai/
  app/
    lib/
      app/
      core/
      features/chat/
      features/models/
      features/providers/
      features/playground/
      features/attachments/
      features/voice/
      features/settings/
    android/
    test/
    integration_test/
  rust/
    src/
      request.rs
      router.rs
      providers/
      local/
      events.rs
      health.rs
    tests/
  model_assets/
    manifest.json
    licenses/
  docs/
    architecture.md
    privacy-data-map.md
    release-checklist.md
  benchmarks/
```

Keep large model weights out of normal Git source history. Pin reproducible model asset separately for test/release packaging. CI checks formatter, static analysis, unit tests, builds, native alignment, dependency vulnerability and license scan, no secret leakage, integration smoke tests. Keep signing material outside repo.

## 13. Current preflight status

- Source archive inspected. Server behavior requiring correction identified.
- Frontend design specification developed. Stitch-generated designs and Flutter exports have not been reviewed here.
- Proposed model identified with official file size and license metadata.
- On the current Windows environment, java and adb were found on PATH; Flutter, Dart, Cargo and rustc were not found on PATH and the usual Android SDK directory was absent. Check alternative installations before setup. No app or toolchain was installed or built as part of this planning task.
- Pending: confirm CreamyRouter reuse rights, current Flutter/AGP/NDK SDK37 compatibility, physical device specs, Play developer account and delivery eligibility, provider-specific test access and optional reporting service details.
- No Android benchmark or Google Play Protect/Play review has been performed. This document sets the plan and acceptance tests for completing those checks.

## Official implementation references
- Android 17 SDK — https://developer.android.com/about/versions/17/setup-sdk
- 16 KB page sizes — https://developer.android.com/guide/practices/page-sizes
- Play for on-device AI (beta) — https://developer.android.com/google/play/on-device-ai
- Qwen official GGUF file — https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF/blob/main/qwen2.5-0.5b-instruct-q4_k_m.gguf
- llama.cpp Android guide — https://github.com/ggml-org/llama.cpp/blob/master/docs/android.md
- Android permission minimization — https://developer.android.com/privacy-and-security/minimize-permission-requests
- Android thermal API — https://developer.android.com/games/optimize/adpf/thermal
- Google Play Device and Network Abuse — https://support.google.com/googleplay/android-developer/answer/16559646
- AI-generated content policy — https://support.google.com/googleplay/android-developer/answer/13985936
- Google Play User Data Policy — https://support.google.com/googleplay/android-developer/answer/10144311
- API key safety — https://help.openai.com/en/articles/5112595-best-practices-for-api-key-safety
- Play Protect — https://support.google.com/googleplay/answer/2812853/
- Flutter performance best practices — https://docs.flutter.dev/perf/best-practices
- Flutter DevTools performance view — https://docs.flutter.dev/tools/devtools/performance
- Flutter app-size analysis — https://docs.flutter.dev/perf/app-size
- Android network access optimization — https://developer.android.com/develop/connectivity/network-ops/network-access-optimization
- Android memory management — https://developer.android.com/topic/performance/memory/manage-app-memory
- Android Vitals excessive wake locks — https://developer.android.com/google/play/vitals/excessive-wakelock
- Android Baseline Profiles — https://developer.android.com/topic/performance/baselineprofiles/overview
- Macrobenchmark metrics and PowerMetric hardware limitations — https://developer.android.com/topic/performance/benchmarking/macrobenchmark-metrics
- Android Studio Power Profiler — https://developer.android.com/studio/profile/power-profiler
- llama.cpp build/runtime dispatch — https://github.com/ggml-org/llama.cpp/blob/master/docs/build.md
- llama.cpp benchmark tool — https://github.com/ggml-org/llama.cpp/blob/master/tools/llama-bench/README.md
- llama.cpp CLI tuning options — https://github.com/ggml-org/llama.cpp/blob/master/tools/cli/README.md
- Official Qwen GGUF variants — https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF/tree/main
- MELTing point, mobile LLM evaluation — https://arxiv.org/abs/2403.12844
- Is Your NPU Ready for LLMs? (preprint, device/framework-specific findings) — https://arxiv.org/abs/2607.05475
