import { getAuth } from "firebase-admin/auth";
import { getFirestore } from "firebase-admin/firestore";
import { HttpsError, onCall } from "firebase-functions/v2/https";
import { onDocumentCreated } from "firebase-functions/v2/firestore";
import { onSchedule } from "firebase-functions/v2/scheduler";
import { deletionStatusCore, preflightDeletionCore, requestDeletionCore, retryDueDeletionJobs, runDeletionJob } from "./engine.js";
import { JOBS } from "./guard.js";

// Production enablement requires a separate rollout after policy decisions.
function enabled(): boolean {
  return process.env.FUNCTIONS_EMULATOR === "true" || process.env.ACCOUNT_DELETION_ENABLED === "true";
}
function requireEnabled(): void {
  if (!enabled()) throw new HttpsError("failed-precondition", "Account deletion rollout is not enabled.");
}
export const requestAccountDeletion = onCall({ region: "us-central1", maxInstances: 10, concurrency: 20, enforceAppCheck: process.env.FUNCTIONS_EMULATOR !== "true" }, async request => {
  requireEnabled();
  return requestDeletionCore(getFirestore(), getAuth(), request.auth, request.data);
});
export const getAccountDeletionStatus = onCall({ region: "us-central1", maxInstances: 10, concurrency: 20, enforceAppCheck: process.env.FUNCTIONS_EMULATOR !== "true" }, async request => {
  requireEnabled();
  return deletionStatusCore(getFirestore(), request.auth, request.data);
});
export const processAccountDeletion = onDocumentCreated({ document: `${JOBS}/{jobId}`, region: "us-central1", timeoutSeconds: 540, retry: true }, async event => {
  if (enabled()) await runDeletionJob(getFirestore(), getAuth(), event.params.jobId);
});
export const retryAccountDeletions = onSchedule({ schedule: "every 5 minutes", region: "us-central1", timeoutSeconds: 540 }, async () => {
  if (enabled()) await retryDueDeletionJobs(getFirestore(), getAuth());
});

export const preflightAccountDeletion = onCall({ region: "us-central1", maxInstances: 10, concurrency: 20, enforceAppCheck: process.env.FUNCTIONS_EMULATOR !== "true" }, async request => {
  requireEnabled();
  return preflightDeletionCore(getFirestore(), getAuth(), request.auth);
});
