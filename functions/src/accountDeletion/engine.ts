import { createHash, randomUUID, timingSafeEqual } from "node:crypto";
import type { Auth } from "firebase-admin/auth";
import {
  FieldValue, Timestamp, type Firestore,
  type DocumentSnapshot
} from "firebase-admin/firestore";
import { HttpsError } from "firebase-functions/v2/https";
import type { CallableAuth } from "../community/types.js";
import { requireAuth } from "../community/authorization.js";
import { FENCES, JOBS } from "./guard.js";

export const STEPS = ["policy", "memberships", "submissions", "personal", "verify", "auth", "complete"] as const;
type Step = typeof STEPS[number];
type Status = "queued" | "running" | "retryable" | "blocked_policy" | "completed";
export type Blocker = { kind: string; path?: string };
export type DeletionJob = {
  uid: string; jobId: string; receiptHash: string; authCreationTime: string;
  status: Status; step: Step; attempts: number; blockers: Blocker[];
  leaseToken?: string; leaseExpiresAt?: Timestamp; nextAttemptAt?: Timestamp;
  serverDataVerifiedAt?: Timestamp; completedAt?: Timestamp;
};
export type JobStatus = { jobId: string; status: Status; step: Step; blockers: Blocker[]; attempts: number };
const LEASE_MS = 120_000;
// Lookup authorization lifetime only; does not delete jobs/fences or shorten an active job.
export const RECEIPT_RECOVERY_MS = 30 * 24 * 60 * 60 * 1000;
const hash = (text: string) => createHash("sha256").update(text).digest("hex");
function status(job: DeletionJob): JobStatus {
  return { jobId: job.jobId, status: job.status, step: job.step, blockers: job.blockers, attempts: job.attempts };
}
function receiptMatches(receipt: unknown, digest: string): boolean {
  return typeof receipt === "string" && /^[a-f0-9]{64}$/.test(receipt)
    && typeof digest === "string" && /^[a-f0-9]{64}$/.test(digest)
    && timingSafeEqual(Buffer.from(hash(receipt), "hex"), Buffer.from(digest, "hex"));
}
function inputObject(input: unknown): Record<string, unknown> {
  if (!input || typeof input !== "object" || Array.isArray(input)) throw new HttpsError("invalid-argument", "Invalid request.");
  return input as Record<string, unknown>;
}

// No UID argument. The callable's verified auth context is the only authority.
export async function requestDeletionCore(
  db: Firestore, authService: Auth, authInput: CallableAuth, input: unknown, now = Date.now()
): Promise<JobStatus> {
  const caller = requireAuth(authInput);
  const data = inputObject(input);
  if (Object.keys(data).some(key => !["confirm", "receiptToken", "requestId"].includes(key))
      || data.confirm !== true || typeof data.receiptToken !== "string"
      || !/^[a-f0-9]{64}$/.test(data.receiptToken)) {
    throw new HttpsError("invalid-argument", "Confirm deletion and provide a persistent 32-byte receipt token; UID overrides are forbidden.");
  }
  const requestId = data.requestId;
  if (requestId !== undefined && (typeof requestId !== "string" || !/^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$/.test(requestId))) {
    throw new HttpsError("invalid-argument", "Invalid request identifier.");
  }
  const authTime = caller.token?.auth_time;
  if (typeof authTime !== "number" || !Number.isFinite(authTime)
      || now / 1000 - authTime > 300 || authTime > now / 1000 + 30) {
    throw new HttpsError("unauthenticated", "Recent reauthentication is required.");
  }
  if (!caller.uid || caller.uid.includes("/") || caller.uid.length > 128) throw new HttpsError("unauthenticated", "Invalid account identity.");
  const receiptToken = data.receiptToken;
  const user = await authService.getUser(caller.uid);
  const validAfter = Math.floor(Date.parse(user.tokensValidAfterTime ?? user.metadata.creationTime) / 1000);
  if (!Number.isFinite(validAfter) || authTime < validAfter) {
    throw new HttpsError("unauthenticated", "Authentication was revoked; reauthenticate.");
  }
  if (user.disabled) throw new HttpsError("permission-denied", "Account is disabled.");
  const fence = db.collection(FENCES).doc(caller.uid);
  const newJob = db.collection(JOBS).doc(typeof requestId === "string" ? requestId : randomUUID());
  // V2 checks known policy holds BEFORE fencing a normal, still usable account.
  // A later policy change is still caught by the worker and stays safely fenced.
  if (requestId && !(await fence.get()).exists) {
    const preview = await preflightDeletionCore(db, authService, authInput);
    if (!preview.eligible) throw new HttpsError("failed-precondition", "A policy decision is required before deletion.", { blockers: preview.blockers, accepted: false });
  }
  return db.runTransaction(async transaction => {
    const existing = await transaction.get(fence);
    if (existing.exists) {
      const existingJob = await transaction.get(db.collection(JOBS).doc(existing.get("jobId")));
      if (!existingJob.exists || existingJob.get("uid") !== caller.uid) throw new HttpsError("internal", "Deletion job is inconsistent.");
      const job = existingJob.data() as DeletionJob;
      if ((requestId && requestId !== job.jobId) || !receiptMatches(data.receiptToken, job.receiptHash)) {
        throw new HttpsError("failed-precondition", "Use the saved request identifier and receipt token.");
      }
      // Explicit repeat requests may retry a failed/policy-held job after its cause
      // is resolved. They never reset a checkpoint or create a second job.
      if (job.status === "retryable" || job.status === "blocked_policy") {
        transaction.update(existingJob.ref, { status: "queued", blockers: [], nextAttemptAt: Timestamp.fromMillis(now), updatedAt: Timestamp.fromMillis(now) });
        job.status = "queued";
      }
      return { ...status(job), blockers: job.status === "queued" ? [] : job.blockers };
    }
    const collision = await transaction.get(newJob);
    if (collision.exists) throw new HttpsError("already-exists", "Request identifier is unavailable.");
    const job: DeletionJob = {
      uid: caller.uid, jobId: newJob.id, receiptHash: hash(receiptToken),
      authCreationTime: user.metadata.creationTime, status: "queued", step: "policy", attempts: 0,
      blockers: [], nextAttemptAt: Timestamp.fromMillis(now)
    };
    transaction.create(newJob, { ...job, createdAt: Timestamp.fromMillis(now), updatedAt: Timestamp.fromMillis(now) });
    transaction.create(fence, { jobId: newJob.id, state: "deleting", createdAt: Timestamp.fromMillis(now) });
    return status(job);
  });
}

export async function deletionStatusCore(db: Firestore, auth: CallableAuth, input: unknown, now = Date.now()): Promise<Omit<JobStatus, "attempts">> {
  const data = inputObject(input);
  if (Object.keys(data).some(key => !["jobId", "receiptToken"].includes(key))
      || typeof data.jobId !== "string" || !/^[a-f0-9-]{36}$/.test(data.jobId)) {
    throw new HttpsError("invalid-argument", "Invalid job identifier.");
  }
  const snapshot = await db.collection(JOBS).doc(data.jobId).get();
  const job = snapshot.data() as DeletionJob | undefined;
  // Receipt is mandatory even for the owner. An authenticated foreign UID can
  // never downgrade itself to bearer access on this endpoint.
  const completedAt = job?.completedAt;
  const recoveryOpen = job?.status !== "completed" || (completedAt instanceof Timestamp
    && completedAt.toMillis() <= now && now - completedAt.toMillis() < RECEIPT_RECOVERY_MS);
  if (!job || !receiptMatches(data.receiptToken, job.receiptHash)
      || (auth != null && auth.uid !== job.uid) || !recoveryOpen) {
    if (job) {
      await db.runTransaction(async transaction => {
        const snapshot = await transaction.get(snapshotRef(db, data.jobId as string));
        const started = snapshot.get("invalidStatusWindow") as Timestamp | undefined;
        const count = started && now - started.toMillis() < 60_000 ? Number(snapshot.get("invalidStatusCount") ?? 0) : 0;
        if (count >= 20) throw new HttpsError("resource-exhausted", "Try again later.");
        transaction.update(snapshot.ref, { invalidStatusWindow: count ? started : Timestamp.fromMillis(now), invalidStatusCount: count + 1 });
      });
    }
    throw new HttpsError("permission-denied", "Deletion status is private.");
  }
  // No user content, UID, document paths or credential hashes leave this endpoint.
  return { jobId: job.jobId, status: job.status, step: job.step, blockers: job.blockers.map(blocker => ({ kind: blocker.kind })) };
}

function snapshotRef(db: Firestore, id: string) { return db.collection(JOBS).doc(id); }

export async function preflightDeletionCore(db: Firestore, auth: Auth, input: CallableAuth): Promise<{ eligible: boolean; blockers: Blocker[] }> {
  const caller = requireAuth(input);
  const user = await auth.getUser(caller.uid);
  const preview: DeletionJob = { uid: caller.uid, jobId: "preview", receiptHash: "", authCreationTime: user.metadata.creationTime,
    status: "queued", step: "policy", attempts: 0, blockers: [] };
  const blockers = await findPolicyBlockers(db, auth, preview);
  return { eligible: !blockers.length, blockers: [...new Set(blockers.map(item => item.kind))].map(kind => ({ kind })) };
}

function scoped(snapshot: DocumentSnapshot, collection: string): boolean {
  const parts = snapshot.ref.path.split("/");
  return parts.length === 4 && parts[0] === "communities" && parts[2] === collection;
}
async function memberships(db: Firestore, uid: string): Promise<DocumentSnapshot[]> {
  // Document-name lookup also finds legacy members with a missing/mismatched uid.
  // listDocuments includes missing parent documents that still have descendants.
  const communities = await db.collection("communities").listDocuments();
  const byPath = new Map<string, DocumentSnapshot>();
  for (const community of communities) {
    const member = await community.collection("members").doc(uid).get();
    if (member.exists) byPath.set(member.ref.path, member);
  }
  const byField = await db.collectionGroup("members").where("uid", "==", uid).get();
  for (const member of byField.docs) if (scoped(member, "members")) byPath.set(member.ref.path, member);
  return [...byPath.values()];
}

export async function findPolicyBlockers(db: Firestore, auth: Auth, job: DeletionJob): Promise<Blocker[]> {
  const blockers: Blocker[] = [];
  try {
    const user = await auth.getUser(job.uid);
    if (user.metadata.creationTime !== job.authCreationTime) blockers.push({ kind: "auth_identity_changed" });
    if (user.providerData.some(provider => provider.providerId !== "password")) blockers.push({ kind: "provider_revocation_policy" });
    if (user.customClaims?.admin === true) blockers.push({ kind: "platform_admin_policy" });
  } catch (error) {
    if ((error as { code?: string }).code !== "auth/user-not-found") throw error;
    // A missing Auth user is valid only after verified cleanup reached its final step.
    if (job.step !== "auth" && job.step !== "complete") blockers.push({ kind: "auth_missing_before_cleanup" });
  }
  for (const member of await memberships(db, job.uid)) {
    if (member.id !== job.uid || (member.get("uid") !== undefined && member.get("uid") !== job.uid)) {
      blockers.push({ kind: "membership_identity_mismatch", path: member.ref.path });
    } else if (member.get("role") !== "member") {
      blockers.push({ kind: "community_role_policy", path: member.ref.path });
    }
  }
  for (const field of ["createdBy", "updatedBy", "primaryLeaderUid"]) {
    const snapshots = await db.collection("communities").where(field, "==", job.uid).get();
    for (const doc of snapshots.docs) blockers.push({ kind: "community_metadata_policy", path: doc.ref.path });
  }
  for (const field of ["createdBy", "updatedBy"]) {
    const snapshots = await db.collectionGroup("dailyQuietTimes").where(field, "==", job.uid).get();
    for (const doc of snapshots.docs) blockers.push({ kind: "shared_qt_content_policy", path: doc.ref.path });
  }
  for (const doc of (await db.collection("communityInvites").where("createdBy", "==", job.uid).get()).docs) {
    blockers.push({ kind: "invite_retention_policy", path: doc.ref.path });
  }
  return blockers;
}

class LeaseLost extends Error {}
class PolicyHold extends Error {
  constructor(readonly blockers: Blocker[]) { super("Policy decision required"); }
}
export type WorkerHooks = {
  // Internal test injection only; never accepted from a callable/request payload.
  beforeStep?: (step: Step) => Promise<void>;
  afterStep?: (step: Step) => Promise<void>;
};

export async function runDeletionJob(
  db: Firestore, auth: Auth, jobId: string, hooks: WorkerHooks = {}
): Promise<"completed" | "busy" | "blocked_policy" | "retryable"> {
  const ref = db.collection(JOBS).doc(jobId);
  const lease = randomUUID();
  const claimed = await db.runTransaction(async transaction => {
    const snap = await transaction.get(ref);
    if (!snap.exists) return false;
    const job = snap.data() as DeletionJob;
    if (job.status === "completed" || job.status === "blocked_policy") return false;
    if (job.status === "retryable" && (job.nextAttemptAt?.toMillis() ?? 0) > Date.now()) return false;
    if (job.leaseToken && (job.leaseExpiresAt?.toMillis() ?? 0) > Date.now()) return false;
    transaction.update(ref, {
      status: "running", blockers: [], leaseToken: lease, leaseExpiresAt: Timestamp.fromMillis(Date.now() + LEASE_MS),
      nextAttemptAt: Timestamp.fromMillis(Date.now() + LEASE_MS),
      attempts: FieldValue.increment(1), updatedAt: Timestamp.now()
    });
    return true;
  });
  if (!claimed) return "busy";
  let lost = false;
  async function current(): Promise<DeletionJob> {
    const snapshot = await ref.get();
    const job = snapshot.data() as DeletionJob;
    if (lost || job.leaseToken !== lease || (job.leaseExpiresAt?.toMillis() ?? 0) <= Date.now()) throw new LeaseLost();
    const fence = await db.collection(FENCES).doc(job.uid).get();
    if (fence.get("jobId") !== jobId) throw new LeaseLost();
    return job;
  }
  async function update(fields: Record<string, unknown>): Promise<void> {
    await db.runTransaction(async transaction => {
      const snapshot = await transaction.get(ref);
      if (lost || snapshot.get("leaseToken") !== lease
          || (snapshot.get("leaseExpiresAt") as Timestamp).toMillis() <= Date.now()) throw new LeaseLost();
      transaction.update(ref, { ...fields, updatedAt: Timestamp.now() });
    });
  }
  const heartbeat = setInterval(() => {
    void update({ leaseExpiresAt: Timestamp.fromMillis(Date.now() + LEASE_MS), nextAttemptAt: Timestamp.fromMillis(Date.now() + LEASE_MS) })
      .catch(() => { lost = true; });
  }, 30_000);
  heartbeat.unref();
  try {
    while (true) {
      const job = await current();
      const step = job.step;
      await hooks.beforeStep?.(step);
      const blockers = await findPolicyBlockers(db, auth, job);
      if (blockers.length) throw new PolicyHold(blockers);
      await current(); // Policy scans/hooks may outlive a lease; fence again before side effects.
      if (step === "policy") {
        // No destructive action until all unresolved shared-data policies pass.
      } else if (step === "memberships") {
        for (const member of await memberships(db, job.uid)) {
          await db.runTransaction(async transaction => {
            const [ownedJob, snapshot, community] = await transaction.getAll(ref, member.ref, member.ref.parent.parent!);
            if (ownedJob.get("leaseToken") !== lease) throw new LeaseLost();
            if (!snapshot.exists) return;
            if (snapshot.id !== job.uid || (snapshot.get("uid") !== undefined && snapshot.get("uid") !== job.uid)
                || snapshot.get("role") !== "member") throw new PolicyHold([{ kind: "membership_changed", path: member.ref.path }]);
            if (community.exists && snapshot.get("status") === "active") {
              const count = community.get("memberCount");
              if (typeof count !== "number" || !Number.isInteger(count) || count < 1) {
                throw new PolicyHold([{ kind: "member_count_reconciliation", path: community.ref.path }]);
              }
              transaction.update(community.ref, { memberCount: count - 1, updatedAt: Timestamp.now() });
            }
            transaction.delete(member.ref);
          });
        }
      } else if (step === "submissions") {
        const submissions = await db.collectionGroup("qtSubmissions").where("uid", "==", job.uid).get();
        for (const doc of submissions.docs) {
          if (!scoped(doc, "qtSubmissions")) continue;
          await db.runTransaction(async transaction => {
            const [ownedJob, snapshot] = await transaction.getAll(ref, doc.ref);
            if (ownedJob.get("leaseToken") !== lease) throw new LeaseLost();
            if (snapshot.exists && snapshot.get("uid") === job.uid) transaction.delete(doc.ref);
          });
        }
      } else if (step === "personal") {
        await db.recursiveDelete(db.collection("users").doc(job.uid));
      } else if (step === "verify" || step === "auth") {
        const personal = db.collection("users").doc(job.uid);
        const descendants = await personal.listCollections();
        if ((await personal.get()).exists || descendants.length || (await memberships(db, job.uid)).length
            || (await db.collectionGroup("qtSubmissions").where("uid", "==", job.uid).get()).docs.some(doc => scoped(doc, "qtSubmissions"))) {
          // A previous partial traversal or an out-of-band Admin write must never
          // advance to Auth deletion. Re-run cleanup from its idempotent start.
          await update({ step: "memberships" });
          throw new Error("Residual data detected");
        }
        if (step === "verify") {
          await update({ serverDataVerifiedAt: Timestamp.now() });
        } else {
          if (!job.serverDataVerifiedAt) throw new Error("Cleanup verification checkpoint missing");
          await current();
          try { await auth.deleteUser(job.uid); }
          catch (error) { if ((error as { code?: string }).code !== "auth/user-not-found") throw error; }
        }
      } else if (step === "complete") {
        // Crash after Auth deletion but before this commit is safe to replay.
        await db.runTransaction(async transaction => {
          const snapshot = await transaction.get(ref);
          if (snapshot.get("leaseToken") !== lease) throw new LeaseLost();
          transaction.update(db.collection(FENCES).doc(job.uid), { state: "deleted" });
          transaction.update(ref, {
            status: "completed", blockers: [], completedAt: Timestamp.now(), updatedAt: Timestamp.now(),
            leaseToken: FieldValue.delete(), leaseExpiresAt: FieldValue.delete(), nextAttemptAt: FieldValue.delete(), lastError: FieldValue.delete()
          });
        });
        return "completed";
      }
      await hooks.afterStep?.(step);
      await current();
      await update({ step: STEPS[STEPS.indexOf(step) + 1] });
    }
  } catch (error) {
    if (error instanceof LeaseLost || lost) return "busy";
    try {
      await current();
      if (error instanceof PolicyHold) {
        await update({ status: "blocked_policy", blockers: error.blockers.slice(0, 50), blockerCount: error.blockers.length, leaseToken: FieldValue.delete(), leaseExpiresAt: FieldValue.delete(), nextAttemptAt: FieldValue.delete() });
        return "blocked_policy";
      }
      const job = await current();
      await update({
        status: "retryable", lastError: "step_failed", leaseToken: FieldValue.delete(), leaseExpiresAt: FieldValue.delete(),
        nextAttemptAt: Timestamp.fromMillis(Date.now() + Math.min(3_600_000, 30_000 * 2 ** Math.min(job.attempts, 7)))
      });
      return "retryable";
    } catch (recoveryError) {
      if (recoveryError instanceof LeaseLost || lost) return "busy";
      throw recoveryError;
    }
  } finally { clearInterval(heartbeat); }
}

export async function retryDueDeletionJobs(db: Firestore, auth: Auth): Promise<void> {
  const due = await db.collection(JOBS).where("nextAttemptAt", "<=", Timestamp.now()).orderBy("nextAttemptAt").limit(20).get();
  for (const doc of due.docs) await runDeletionJob(db, auth, doc.id);
}
