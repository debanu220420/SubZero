# Android release preparation

The Android App Bundle separates the ARM64 app from the install-time Qwen asset pack. Keep the existing standalone APK as the 0.1.0 baseline. The bundle script stages the same model, checks its pinned hash and keeps the license files in the base module.

Run `scripts/build-bundle.ps1` with Flutter on PATH for an internal bundle. Add `-Realtime` to exercise the experimental voice path with a compatible configured gateway. For the distribution build, use `-Distribution` with the owner-managed upload keystore supplied through `FLUX_KEYSTORE`, `FLUX_KEY_ALIAS`, `FLUX_STORE_PASSWORD` and `FLUX_KEY_PASSWORD`. Keep credentials outside the checkout. Distribution builds omit the experimental voice controls. The bundle is written to `build/app/outputs/bundle/release/app-release.aab`.



## Reporting endpoint

Set `FLUX_REPORT_URL` to the complete HTTPS URL before building the APK or bundle. The URL is public build configuration. Distribution builds require it. An internal build without that setting displays an unavailable message in the report dialog.

The app posts JSON with exactly two fields, `reason` and `excerpt`. The reason is one of `harmful`, `hateful`, `sexual`, `privacy` or `other`. The excerpt is the user's reviewed text, limited to 4,000 characters. The service must send HTTP 204 after accepting the report. Protect the endpoint with server-side validation and rate limiting. Establish report access, retention, and review procedures before collecting real reports.

On a configured test build, report a synthetic reply and verify that the service receives only the edited excerpt and selected reason. Repeat with the network disabled and confirm the app preserves the draft and shows a delivery error. Test that closing the dialog before Send makes no request.

## Device acceptance

Use a physical ARM64 phone for performance results. Keep fixture responses and device logs free of real chat content and credentials.

| Test | Evidence to record |
|---|---|
| Fresh install and offline Qwen | Install a standalone APK or the AAB generated with bundletool local testing. Enable airplane mode before first launch, verify the local reply, stop one generation and confirm the partial text remains. Record Android version and page size. |
| Reporting | Run the report acceptance steps above against the approved test service. Record accepted, offline and cancelled outcomes. |
| Authorized providers | Exercise Responses streaming and cancellation with an authorized test key. In an internal realtime build, verify interruption, mic permission denial and resource cleanup on app backgrounding. |
| Performance | Record cold and warm time to first token, latency to stop, thermal state and battery change on the same device and workload. Mark measurements with the build, test duration and sample size. |

## Draft data inventory

| Data | Where it goes |
|---|---|
| Chat text and supported files | Local Qwen runs on the device. A confirmed cloud request sends conversation context and selected attachments to the configured gateway. The gateway's own processing and retention policies apply. |
| Credentials | Android Keystore protects locally stored API keys. A key authenticates requests only to its configured gateway. The experimental voice build exchanges a key for a short-lived session credential. |
| Conversation history | Normal history uses app-private SQLite. Temporary chat stays out of history. Saved records include attachment names and available model, timing and token-count information. |
| Microphone and speech | The default speech flow asks for microphone permission. The user can enable a network-capable OS speech service. The internal realtime path sends microphone audio to the displayed gateway after the user starts the session. |
| Reports | The app sends the selected reason and edited excerpt to the configured reporting service after confirmation. The operator defines retention and handling. |

Finalize the Data safety form and privacy policy using the actual release configuration and distribution terms. Validate a fresh install and first inference in airplane mode on ARM64, including a 16 KiB page-size target. Test authorized gateways and the production reporting destination before submission.

- [Android install-time asset delivery](https://developer.android.com/guide/playcore/asset-delivery/integrate-java)
- [Google Play AI-generated content policy](https://support.google.com/googleplay/android-developer/answer/13985936)
- [Google Play Data safety guidance](https://support.google.com/googleplay/android-developer/answer/10787469)
