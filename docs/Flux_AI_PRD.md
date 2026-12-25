# Flux AI — Product Requirements Document (PRD)

**Version:** 1.0 | **Date:** 18 December 2026  
**Status:** Proposed implementation baseline | **Platform:** Android 17 (API 37)  
**Companion:** Flux_AI_TRD.md | **Source:** Flux_AI_Prebuild_Plan.md, revision 2.1

## 1. Product summary

Flux AI is a lightweight, local-first personal AI playground for Android. Users can talk to a bundled Qwen 0.5B model completely offline, connect their own AI API keys and custom gateway URLs, and use one conversational interface across supported providers. The product combines everyday AI chat with technical control over models, multiple keys, routing, reasoning effort, attachments, voice, privacy and usage.

**Product promise:** install once, start chatting offline, add cloud providers when desired, and always understand which model and destination handled each response.

### Goals

- Deliver an immediately usable, low-friction AI client without a compulsory account or central inference server.
- Provide genuine token streaming, reliable cancellation, useful conversation history and a native mobile interaction experience.
- Support at least ten independent API credentials for one provider, multiple providers and custom gateways, with transparent quota-aware routing.
- Keep idle activity negligible and actively optimize energy per useful output while preserving quality, speed and user choices.
- Give users explicit control over local versus cloud execution, sensitive content, temporary conversations and credentials.

### Non-goals for the initial release

- Hosting a universal cloud proxy or selling API access to other users.
- Training models or shipping frontier-scale models on the phone.
- Replicating another AI service's proprietary interface or subscription features.
- Running a desktop server, Ollama daemon, background autonomous agent or arbitrary shell execution.
- Supporting every possible gateway protocol, file type or model parameter automatically. Compatibility must be verified and expressed honestly.
- Compulsory synchronization, advertising, tracking or subscription infrastructure.

## 2. Audience and use cases

| Persona | Need | Representative scenario |
|---|---|---|
| Everyday user | Instant AI chat, including offline | Explain a concept on a commute |
| Student or researcher | Documents, short summaries, reasoning controls | Attach a PDF and choose a capable cloud model |
| Developer/power user | Custom URLs, model options, many API keys | Configure two gateways and ten keys for one |
| Privacy-conscious user | Keep content local, disposable chats | Rewrite text with Qwen in airplane mode |
| Voice-first user | Hands-free conversational interaction | Ask a question aloud, interrupt playback and end |

## 3. Release scope

P0 is the reliable core and internal alpha acceptance. P1 completes the usable beta. P2 includes enhancements for full v1 when the supporting integrations are proven. All listed P0/P1 features must be exercised in the release acceptance suite. P2 items can ship in stages without hiding unavailable features behind nonfunctional controls.

| Priority | Scope |
|---|---|
| P0 | Bundled offline Qwen, chat, true streaming cloud gateway, provider/model/key management, multi-key routing, cancellation, basic history and search, temporary chat, credential protection, accessible light/dark interface, reporting |
| P1 | Attachments, reasoning effort, playground and presets, STT→LLM→TTS voice, provider protocol adapters, usage/diagnostics, export, adaptive screens |
| P2 | Realtime speech-to-speech on compatible providers, branching, folders, side-by-side model comparison, advanced strategies and optional user-controlled credential broker |
| Later | Model fusion, multi-stage agent pipelines, broader tools, semantic retrieval, sync, larger local models and additional file formats |

### Dependencies and assumptions

- Android 17 targeting, proposed minimum Android 10/API 29, initial ARM64 support. Final supported device matrix depends on runtime testing.
- Qwen2.5-0.5B-Instruct Q4_K_M GGUF is the initial local model. The official file is approximately 491 MB. The installation must include the assets before the app promises offline-first readiness. App-shell and model sizes are reported separately.
- Users supply authorized API credentials and a permitted gateway. Flux AI does not provide free cloud inference or bypass shared quotas.
- Speech, tools, attachments and reasoning parameters depend on actual model/provider capabilities. Local Qwen is text-only.
- A network-accessible reporting destination must be available before public distribution. No central inference backend is required.
- The proposed design style and name are working decisions. Confirm app name availability, distribution identity, and final design assets before publishing.

## 4. Product experience

### 4.1 Navigation map

```mermaid
flowchart TD
    Chat["Chat workspace"] --> Model["Model selector"]
    Chat --> Voice["Voice session"]
    Chat --> Attach["Attachment tray"]
    Chat --> Drawer["Conversation drawer"]
    Model --> Local["On-device Qwen"]
    Model --> Cloud["Cloud providers"]
    Drawer --> Settings["Settings"]
    Settings --> Keys["Providers and keys"]
    Settings --> Route["Routing and usage"]
    Settings --> Play["AI playground"]
    Settings --> Device["Local model and performance"]
```

The chat workspace is the primary surface. New installations open to Qwen 0.5B. Users can switch models through the header, open history through the drawer and access technical settings only when needed. There is no permanent bottom navigation bar occupying the conversation area.

### 4.2 Core user journeys

1. **First launch offline:** install app and model fully, launch in airplane mode, compose a text prompt, observe loading and token generation, cancel or read the answer. No sign-in or API configuration required.
2. **Connect a gateway:** choose Add provider, enter display name, protocol, base URL and first key, explicitly test connection, configure or discover models, add additional credentials, and choose the model for chat.
3. **Daily chat:** select local or cloud model, type or attach content, set supported effort, receive streaming output with provenance, copy/edit/regenerate/stop as appropriate.
4. **Handle failure:** a key cools down, eligible authorized key is selected before output when retry is safe, or user sees an actionable error. A response interrupted after output preserves partial text and offers retry.
5. **Private session:** enter temporary chat with clear state, use local or an explicitly approved cloud destination, then discard the temporary session. No local history or persistent content cache.
6. **Voice:** tap voice, grant microphone permission on demand, speak, see transcript, hear response and use mute/interrupt/end. Show whether recognition and speech are local or remote.
7. **Playground:** choose model/preset, edit system prompt and compatible parameters, run prompt and inspect response/usage. Optional comparison is explicitly initiated.
8. **Report response:** open the response action menu, select reason, review the content to be submitted, confirm and receive an in-app submission result or clear offline status.

## 5. Functional requirements and acceptance

Every requirement has an ID used in the TRD and implementation tickets. Each acceptance criterion is mandatory within its release priority.

| ID | Priority | Requirement | Acceptance criteria |
|---|---|---|---|
| FR-01 | P0 | Offline-first launch | With installed assets and airplane mode, fresh install opens directly to a usable composer with Qwen selected. A text prompt produces an actual local response without network or an API key. Loading and failure states are visible. |
| FR-02 | P0 | Conversation experience | Users can send multi-line text, see genuine incremental supported output, stop generation, edit and resend, regenerate, copy and share. Interruption retains partial content and clearly marks status. |
| FR-03 | P0 | Model picker and provenance | Search/select enabled local/cloud models, see availability and compatibility, and identify actual model and provider or On device in every completed response. Recent selection is remembered. |
| FR-04 | P0 | Provider management | Add/edit/remove providers and canonical base URLs, select supported API format, configure custom headers, connection-test and discover or manually register models. Validation errors specify the affected field. |
| FR-05 | P0 | Multi-key management | Add/bulk-import/label/enable/disable/remove at least 10 keys under one provider. Mask credentials by default, show per-key status, handle shared quota and invalid credentials without losing healthy keys. Never expose raw keys in diagnostics. |
| FR-06 | P0 | Routing and resilience | Manual and smart routes preserve requested capabilities, user restrictions and privacy boundaries. Eligible key rotation respects shared quotas and Retry-After. Safe bounded retries occur before output; no automatic duplicated or mixed response after output. Cross-provider fallback requires explicit policy/consent. |
| FR-07 | P0 | Normal history | Save normal conversations and partial state locally. Search, rename, pin, archive and delete; restore accessible conversation state after process death. History scales by pagination. |
| FR-08 | P0 | Temporary chat | Enter/exit visibly. Conversation content is not persisted, indexed, logged or included in backup. Any private staging is cleaned up. Provider retention disclosure appears when cloud mode is used. |
| FR-09 | P0 | Security and privacy controls | Credentials are encrypted using platform-protected key material. Users can remove keys and data. Local-to-cloud transfer requires clear destination approval. No secret leakage into logs, crash events or exports. |
| FR-10 | P1 | Attachments | Use system pickers to select images, text/code and supported PDF content. Show file preview, size, status, removal, processing/cancel and compatibility errors. Choose a compatible model before cloud transfer. Do not silently truncate. |
| FR-11 | P1 | Reasoning/parameters | Show only supported effort values and parameter controls. Unsupported Qwen controls are hidden or clearly unavailable. Explicit selected options map to provider-specific requests. |
| FR-12 | P1 | Voice assistant | User-initiated recording, recognition, AI response and speech playback. Permission denial, recognition/TTS unavailable, interruption, audio focus and end states recover gracefully. Clear indication of local/cloud processing. |
| FR-13 | P1 | Playground | Editable system/user prompts, compatible generation parameters, Run/Stop, response output and named presets. Settings are explicit and independently controlled from normal chat preferences. |
| FR-14 | P1 | Usage and diagnostics | Display available token counts, duration, response source, key status and routing decisions. Clearly mark estimated cost/usage and unavailable values. No prompt/answer or credential content in diagnostic records. |
| FR-15 | P1 | Export and storage | Export selected normal chat as Markdown or JSON using system share/save flow. Exclude credentials by default. Manage downloaded model data, attachments and local history; report actual storage usage. |
| FR-16 | P0 | Model and power management | Display installed model, loading/generating/unavailable state, storage and performance preferences. Default Balanced and expose Battery saver and Performance. Preserve user intent and explain resource limitations. |
| FR-17 | P0 | AI safety and in-app reporting | Apply appropriate safety controls to supported local and cloud outputs. Report offensive content from within the app using a working submission flow and user-reviewed payload. No fake reporting success. Verify before public release. |
| FR-18 | P0 | Accessible native experience | Light/dark theme, minimum 48dp targets, adequate contrast, dynamic text, screen-reader semantics, keyboard-safe composer, meaningful error messages and responsive phone layouts. |
| FR-19 | P2 | Realtime voice | On supported provider, speech-to-speech session with live transcript, user interruption and visible mic state. No indefinite background recording. Unavailable unless integration works. |
| FR-20 | P2 | Advanced workspace | Optional model comparison, branches, folders and advanced strategies. Concurrent inference is explicit and usage is attributable. |

## 6. Non-functional requirements

Targets are proposed release engineering budgets to be measured on a representative ARM64 midrange device with 6–8 GB RAM. Include a 4 GB device if supported, flagship and Android 17 device. Results vary by model, SoC and network.

| ID | Requirement | Target / test |
|---|---|---|
| NFR-01 | Responsiveness | Cold UI startup p95 ≤ 1.5 s with local model unloaded; user input feedback ≤ 100 ms. |
| NFR-02 | Router overhead | Internal p95 ≤ 10 ms for up to 10 providers/100 total keys; exclude network and inference. |
| NFR-03 | Streaming | First meaningful upstream delta shown promptly, UI overhead ≤ 100 ms; subsequent bounded updates; no artificial streaming. |
| NFR-04 | Smooth UI | ≥ 95% frames meet display deadline on representative scroll and streaming workload; test 60 and 120 Hz where relevant. |
| NFR-05 | Local inference | Benchmark time to first token, sustained tokens/s, peak RAM and energy per task; initial balanced target ≥ 5 generated tokens/s on reference device; no OOM in supported workload. |
| NFR-06 | Cancellation | Local stop p95 ≤ 300 ms where backend supports it; no stale updates after cancellation acknowledged. |
| NFR-07 | Idle resources | Zero unsolicited background network requests, no idle microphone or app-held wake locks; compare eight-hour idle runs. |
| NFR-08 | Energy efficiency | Measure joules or mWh per fixed task plus latency and quality; investigate repeatable >10% regression beyond measurement noise after baseline. No promised battery percentage before test. |
| NFR-09 | Footprint | Initial ARM64 app-shell download aim ≤ 30 MB excluding model assets; report actual compressed and installed sizes and peak memory separately. |
| NFR-10 | Confidentiality | Secure credential storage, HTTPS validation, minimal permissions, no secrets/user content in metadata-only telemetry, no persisted temporary content. |
| NFR-11 | Reliability | No duplicate/corrupted message after cancellation, network loss, process death or migration; bounded retries and explicit recovery. |
| NFR-12 | Compatibility | Android 17 behavior and older supported versions; every native library and package supports 16 KB pages as applicable; signed release. |
| NFR-13 | Compliance | Accurate privacy disclosures, AI content safety and reporting, minimal permission use, license and dependency review, Play pre-launch checks. No guarantee of Play approval. |

## 7. Visual identity and screen checklist

Use the agreed restrained jade/ivory Material 3 direction, with readable native layouts and a distinctive response-provenance indicator. Product UI must avoid ornamental animations, excessive cards, gradient decoration and dense technical chrome in ordinary conversations.

| Token | Light | Dark |
|---|---|---|
| Background | #F8F7F4 | #0D100F |
| Surface | #FFFFFF | #161A18 |
| Secondary surface | #EFEEEA | #202623 |
| Text | #1C211F | #EDF0ED |
| Muted text | #626A65 | #A0AAA3 |
| Border | #DFE2DD | #303A34 |
| Accent | #176B55 | #77C9A8 |
| Selected surface | #E1EFE8 | #213B30 |

Use Inter and system monospace for code/model IDs. 4dp spacing foundation, 20dp default horizontal margins, 48dp minimum touch targets, 16sp chat body, 12–14sp labels/metadata with accessibility scaling, restrained state-driven transitions. Ensure contrast for real text/token pairings and interactive states.

Design all screens in light and dark at 360/393/430dp and adapt to tablets/foldables. Existing Stitch exports, when supplied, are design references requiring functional review.

| Screen | Primary task and states |
|---|---|
| 01 New chat | Qwen selected, ready to type, offline, no cloud setup |
| 02 Active chat | Stream / stop / partial / complete, response provenance and actions |
| 03 Composer | Keyboard-open, multiline, attachment previews, supported effort |
| 04 Model picker | Search, local/cloud groups, unavailable/selected models |
| 05 Local model | Installed/loading/low memory/thermal limit, power profiles |
| 06 Effort selector | Only provider-supported values and descriptions |
| 07 History | Empty, recent, search, rename/archive/delete |
| 08 Providers | Add/edit/test, model catalog, connection failures |
| 09 API keys | Ten-key list, masked values, invalid/rate-limited/cooldown |
| 10 Routing | Strategy, fallback restriction, route trace, failure explanation |
| 11 Attachments | Picker, preview, progress, capability conflict, cancellation |
| 12 Voice | Listening, thinking, speaking, muted, disconnected, permission denied |
| 13 Temporary chat | Privacy state, cloud-retention disclosure, discard |
| 14 Playground | System prompt, compatible params, preset, run/stop, comparison later |
| 15 Usage | Metrics, estimates, route history, empty/unavailable |
| 16 Settings | Model, providers, battery, privacy, export and accessibility |

Add report preview/submission states within the message menu, destination confirmation before local-to-cloud transfer, a low-storage state for model setup and a model checksum/unavailable recovery state.

## 8. Analytics and success measurement

Use content-free, local diagnostics by default. No compulsory tracking. If a later opt-in crash/analytics service is added, update the data map and privacy disclosures before enabling it.

- First-run success: offline prompt completed from fresh install.
- Time to interactive and first response; cancellation success.
- Successful request ratio per gateway and retry behavior, excluding intentional cancellation.
- Unsolicited network requests, wake locks and mic uptime during idle (should be zero).
- Energy per fixed local token workload, cloud task and voice session; sustained thermal performance.
- Report-flow completion and privacy assertions.
- Peak PSS, UI frame timing and attachment processing.

## 9. Milestones and release criteria

| Milestone | Approximate timing | Product outcome |
|---|---|---|
| M0 Preflight | Week 1 | Design and SDK/toolchain compatibility verified, license decision, target devices, backlog |
| M1 Vertical slice | Weeks 2–3 | One functional Flutter→Rust→cloud stream and air-gapped local Qwen conversation; baseline performance |
| M2 Alpha | Weeks 4–5 | Core chat, persistence, temporary mode, vault, accessible design primitives |
| M3 Routing | Weeks 6–7 | Custom gateways, 10+ credentials, model capability catalog, bounded failover |
| M4 Playground | Weeks 8–9 | Attachments, effort, presets and usage |
| M5 Voice | Weeks 10–11 | Voice STT→LLM→TTS and lifecycle checks |
| M6 Hardening | Weeks 12–13 | Security, safety/reporting, measured energy improvements and UI refinement |
| M7 Beta | Weeks 14–16 | Signed AAB, internal/closed tests, privacy and policy review, pre-launch checks |
| M8 v1 | After beta | Validated realtime/advanced features, staged production rollout |

Timeline assumes a part-time individual developer and is illustrative. Release readiness depends on passing requirements, supported integrations, physical-device tests and review.

## 10. Decisions and open items for implementation

| Item | Proposed default | Completion condition |
|---|---|---|
| Source reuse | Independently implement routing concepts until authorization is confirmed | Verify CreamyRouter license/permission before copying code |
| Model distribution | Install-time model asset | Verify beta AI pack eligibility, AAB size, accessible file and fresh airplane-mode install |
| Device coverage | ARM64, Android 10+ proposed | Real memory/thermal tests and SDK compatibility |
| Cloud adapters | OpenAI-compatible first, others by documented capability | Test against actual authorized endpoints |
| Reporting | Minimal user-consented destination | Functional end-to-end developer report flow before public release |
| Design assets | Existing Stitch designs and this token/screen spec | Review supplied screens and implement accurate adaptive Flutter layout |
| Public release | Google Play distribution target | Signing, app naming, account readiness, policy/privacy and successful testing |

## 11. Antigravity handoff

Place this PRD and Flux_AI_TRD.md in the project root or docs directory and use both as the implementation contract. Use the FR/NFR identifiers for tasks and acceptance tests. Preserve priority ordering and report unmet requirements explicitly. Start with the smallest working vertical slice and evidence from actual tests before expanding. Implement real integrations only when the capability is available. Use mocks only in clearly identified tests/developer fixtures. Refer to the TRD for architecture, data models, security boundaries, technical contracts and benchmark protocol.

