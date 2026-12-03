# Account deletion receipt policy — Phase 5B

Local-only implementation, 2026-12-03. No production rollout approval is implied.

## Authorization

Every status request requires the bound job ID AND a valid 32-byte random receipt (64 lowercase hexadecimal characters). Verified owner Auth alone is insufficient. If a verified Auth context is present, its UID must equal the job owner; a foreign authenticated UID is denied even with the correct receipt. With no Auth context, a valid receipt may read minimal status after the owner's Auth account is gone.

The UID comes from the authenticated deletion request, never a supplied UID. A transaction binds UID/fence, request ID, and SHA-256(receipt). Repeating the same request requires the same binding and never resets deletion checkpoints. The client persists UID/project/requestID/receipt in app-owned ThisDeviceOnly Keychain BEFORE dispatch. No Firebase Auth Keychain enumeration or deletion is involved.

The iOS client refuses A status transport while primary Auth is B. It does not use its secondary anonymous Firebase app to bypass that check and does not sign B out. It also discards an in-flight response if primary Auth identity changed. Polling retains A's receipt and local data while B is active and resumes on A/nil. Therefore A's local cleanup can now be deferred until logout; this is intentional. B's local data and pending writes remain preserved.

## Lifetime and recovery

A non-completed job remains recoverable while its processing/retry/policy hold continues. Completed jobs allow lookup for **30 days from the immutable server completedAt**; at exactly the boundary the receipt is expired. Polling and retries do not extend that interval. Missing, malformed, or future completedAt on a completed job fails closed, as does a missing/invalid receipt hash. Existing normal completed jobs already have completedAt. No legacy job is rewritten, deleted, or reassigned.

Thirty days is the Phase5B technical recovery window, not a legal/personal-data retention decision. Job/fence/hash retention or scheduled deletion is NOT implemented by this change. Any future metadata purge must not remove the evidence before the recovery window closes. Active/policy-held jobs currently have no expiry; resolve holds and retention policy before rollout.

After expiry, the server denies status, including an otherwise authenticated owner. A client offline beyond the window cannot claim completion or automatically delete local records from an expired receipt; it retains/quarantines its own ticket/data pending a separately approved recovery/support process. This limitation and the 30-day choice need product review before production activation. No new UI is added here.

Receipts are reusable during the window for polling, process restarts, multiple network attempts, and response-loss recovery. Consuming a receipt on the first read would break those requirements. No rotation/revocation API is added. A trusted change removing/invalidating the stored hash would fail closed, but production revocation/retention procedures require separate design and approval.

## Information and abuse boundaries

The response contains only the supplied jobId (echo, not an additional identifier), status, step, and blocker categories. No UID/email/content/document path/receipt/hash/auth metadata/attempt count is returned. Errors do not include supplied credentials. Do not log callable payloads, receipt-bearing tickets, authorization headers, or raw job IDs; QA logs redact UUID/64hex values. Server core/callable contains no receipt payload logging. Cloud logging/debug middleware still needs validation before rollout.

The receipt has 256 bits of cryptographic entropy, independent of the UUID request identifier. Hash comparison is constant-time for valid hashes. Twenty invalid requests per known job per 60 seconds are throttled, while legitimate recovery is not locked out by an attacker exhausting that budget. This is not a global IP/device rate limiter, and valid stolen receipts are not individually rate-limited by the core. Function instance/concurrency controls and cloud App Check are additional controls; cloud enforcement is not proven by Emulator tests.

**Bearer limitation:** an anonymous holder of a stolen valid receipt can query minimal status until expiry. A server cannot infer which human or other Firebase app is logged in elsewhere. Rejecting authenticated B does not mean “only the original human can ever query.” A malicious holder can deliberately omit Auth. The normal iOS app enforces the primary-session restriction, but that is not device-wide or human identity proof.

No changes are made to the deletion worker's leases, retries, policy holds, Job/Fence lifecycle, recursive cleanup, or Auth-last ordering. No production Functions/Rules deployment, existing user deletion, or Git integration is included.
