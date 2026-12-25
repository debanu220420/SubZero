## ADDED Requirements

### Requirement: Explicit cloud routing
The system SHALL direct remote requests only to selected configured HTTPS gateways, isolate each provider's credentials, and stop failover after output.

#### Scenario: Rate limit before response
- **WHEN** an enabled key is rate limited before output
- **THEN** the engine may select another eligible key within the configured provider and retry budget

### Requirement: Private history
The system SHALL keep new chat content in memory until the user explicitly saves it. The system SHALL retain explicitly saved snapshots locally and keep temporary conversations out of persisted history.

#### Scenario: Save a conversation
- **WHEN** the user selects Save This Chat for a regular conversation
- **THEN** the app saves the current snapshot on the device and confirms the outcome

#### Scenario: Continue a previously saved chat
- **WHEN** the user adds messages to a restored conversation
- **THEN** the saved snapshot remains unchanged until the user saves again

#### Scenario: Temporary chat exit
- **WHEN** the user exits temporary chat
- **THEN** the temporary conversation is discarded and no chat history record is written

### Requirement: Offline and voice capability
The system SHALL expose readiness truthfully, allow local inference without network when installed, and ask for microphone permission only when needed.

#### Scenario: Missing local runtime
- **WHEN** the local model is absent or runtime unavailable
- **THEN** local chat reports the blocker without silently choosing a cloud destination

### Requirement: Bounded resource use
The system SHALL bound generation, attachment sizes, cancellation and retries and avoid background inference.

#### Scenario: Stop generation
- **WHEN** the user requests stop
- **THEN** the active generation is cancelled and partial text is retained


### Requirement: Responses stream and PDF input
The system SHALL support the configured Responses endpoint and require an explicit PDF capability declaration before dispatch.

#### Scenario: Incomplete response
- **WHEN** a Responses stream fails or disconnects before a completed event
- **THEN** already delivered text remains visible and Subzero does not replay the request

#### Scenario: Unsupported PDF destination
- **WHEN** a PDF is selected with a model without declared PDF support
- **THEN** the app prevents dispatch and identifies the compatibility requirement

### Requirement: Foreground realtime voice
The system SHALL limit experimental realtime sessions to an explicitly approved HTTPS gateway and stop audio resources when the foreground session ends.

#### Scenario: User interrupts playback
- **WHEN** the user interrupts a realtime reply
- **THEN** Subzero stops queued audio and asks the provider to retain only the played portion

#### Scenario: App leaves the foreground
- **WHEN** an active session loses the foreground
- **THEN** capture and playback stop and Subzero closes the realtime connection

### Requirement: Install-time offline model
The system SHALL include the verified Qwen model in the Android package delivered at installation.

#### Scenario: Fresh Play installation in airplane mode
- **WHEN** a supported device completes installation and starts Subzero with networking disabled
- **THEN** the app can read and verify the installed model before generating text


### Requirement: In-app response reporting
The system SHALL allow a user to report generated content from inside the app. Reports SHALL contain only a reason and the reviewed excerpt and go to the HTTPS reporting endpoint configured for the app build.

#### Scenario: Review and submit a report
- **WHEN** the user opens the report dialog for an assistant response
- **THEN** the app displays the reporting destination, allows the user to edit the excerpt and requires an explicit send action

#### Scenario: Delivery cannot be confirmed
- **WHEN** the endpoint is missing, the request fails or the service does not acknowledge the report
- **THEN** the app shows the appropriate unavailable or failure state and does not claim success


### Requirement: Optional model IDs and discovery
The system SHALL allow saving a provider without any model IDs. It SHALL allow manual model IDs in the provider editor and key-management screen.

#### Scenario: Add an API key
- **WHEN** the user saves a key for a configured HTTPS gateway
- **THEN** the app securely saves the key and requests that gateway's model catalog using the new key
- **AND** the app merges discovered IDs with existing manual IDs without duplicates

#### Scenario: Model discovery fails
- **WHEN** the gateway fails to return its model catalog after a key is saved
- **THEN** the key and manually entered model IDs remain saved, and the app offers manual model entry


### Requirement: Official Gemini API preset
The Add Provider screen SHALL offer a Gemini Developer API preset for Hydrogen, Helium and Neon. It SHALL use the existing Gemini streaming transport and require a user-provided API key. No subscription entitlements shall be inferred from the preset.

#### Scenario: Choose the Gemini API preset
- **WHEN** the user selects Use Gemini API Preset while adding a provider
- **THEN** the form shows the official HTTPS endpoint, the Gemini protocol and editable model IDs for Hydrogen, Helium and Neon


### Requirement: Reviewed follow-ups and gateway testing
The system SHALL allow a user to approve text-only follow-ups for the current in-memory chat and the selected gateway and model. Requests containing attachments or using a changed destination SHALL require fresh confirmation.

#### Scenario: Edit an existing gateway
- **WHEN** the user changes a saved provider to a different HTTPS origin
- **THEN** keys created for the previous origin stay in the vault and cannot authenticate requests to the new origin

#### Scenario: Test a provider or API key
- **WHEN** the user selects Test for a provider or key
- **THEN** the app requests only models, applies only the selected key if present, and shows an in-progress, success or failure result
- **AND** a valid empty model catalog is reported distinctly from an endpoint failure
