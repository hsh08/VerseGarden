# LocalQA build contract

LocalQA is a Debug-derived Simulator build. Its Firebase project and loopback endpoints are fixed at compile time; it never selects standard Firebase options when launched from the app icon. Debug and Release keep their existing standard configuration.

## Shared files

- `VerseGarden-Local-QA` shared scheme and LocalQA build settings
- FirebaseBootstrap, LocalQAConfiguration and the DEBUG-only LocalQAOnly startup guard
- `Config/LocalQA-Info.example.plist` and metadata regression tests

## Private setup

Copy the example to `Config/LocalQA-Info.plist` (Git ignored), or link that ignored file to an existing private metadata file. Fill simulatorID and environmentID from the same dedicated QA environment. Keep the demo project/host/ports unchanged. The example's Simulator placeholder is intentionally invalid. No credentials belong in this plist.

Provision a private Auth/Firestore/Functions Emulator environment using the existing loopback ports. Its readiness service must answer GET `http://127.0.0.1:34401/ready` with status=ready, projectId=demo-versegarden-deletion-phase1, simulatorUDID and environmentID matching the private metadata. The backend readiness implementation, emulator state, account credentials, exports, scripts and machine IDs stay outside this repository.

Select VerseGarden-Local-QA and the matching dedicated Simulator, then Run. No Run environment variables are needed. A missing private Info file fails the LocalQA build; invalid/mismatched metadata, a wrong Simulator or an unavailable readiness service blocks startup. Production GoogleService-Info.plist is excluded from LocalQA output. Standard Debug/Release do not read the private QA Info file.

A user scheme may remain private, but should use the same LocalQA configuration. Keep the existing bundle ID, signing/Keychain contract and Firebase default app/googleAppID when updating an established QA environment; changing those requires a separate data/authentication review. Never connect a new UID dataset to an old QA device without planning isolation.

## Checks

Run `scripts/tests/run_qa_configuration.sh` and `scripts/tests/run_account_stores.sh` with Xcode's developer directory selected. Build Debug and Release from a clean checkout. LocalQA builds additionally require the private Info file. Release output must contain neither VGLocalQA metadata nor the QA startup guard/emulator switches. No Simulator UI automation is required.
