import assert from "node:assert/strict";
import { randomBytes, createHash } from "node:crypto";
import test from "node:test";
import { initializeApp, deleteApp } from "firebase-admin/app";
import { getAuth, type Auth } from "firebase-admin/auth";
import { getFirestore, Timestamp, type Firestore, type DocumentReference } from "firebase-admin/firestore";
import { requestDeletionCore, deletionStatusCore, runDeletionJob, retryDueDeletionJobs, RECEIPT_RECOVERY_MS, type DeletionJob } from "./engine.js";
import { FENCES, JOBS, requireActiveAccounts } from "./guard.js";
import { createCommunityInviteCore, redeemCommunityInviteCore, regenerateCommunityInviteCore, revokeCommunityInviteCore } from "../community/invites.js";
import { setCommunityMemberRoleCore, getMyCommunitiesCore } from "../community/roles.js";
import { submitCommunityQTCore } from "../community/submissions.js";
import { hashInviteCode } from "../community/inviteCodes.js";

// Never allow this destructive fixture suite to fall back to a cloud project.
assert.match(process.env.FIRESTORE_EMULATOR_HOST ?? "", /^(127\.0\.0\.1|localhost):\d+$/);
assert.match(process.env.FIREBASE_AUTH_EMULATOR_HOST ?? "", /^(127\.0\.0\.1|localhost):\d+$/);
const projectId = "demo-vg-account-deletion-core";
const app = initializeApp({ projectId }, "account-deletion-core");
const db: Firestore = getFirestore(app), auth: Auth = getAuth(app);
const caller = (uid = "A", extra: Record<string, unknown> = {}) => ({ uid, token: { auth_time: Math.floor(Date.now() / 1000), ...extra } });
let receipt: string;
async function request() { return requestDeletionCore(db, auth, caller(), { confirm: true, receiptToken: receipt }); }
const denied = (promise: Promise<unknown>, code: string) => assert.rejects(promise, error => (error as { code?: string }).code === code);
async function resume(jobId: string) {
  await db.doc(`${JOBS}/${jobId}`).update({ nextAttemptAt: Timestamp.fromMillis(0) });
  return runDeletionJob(db, auth, jobId);
}
async function missing(uid: string) { await denied(auth.getUser(uid), "auth/user-not-found"); }
async function dump(ref: DocumentReference): Promise<unknown> {
  const result: Record<string, unknown> = { doc: (await ref.get()).data() ?? null };
  for (const collection of await ref.listCollections()) {
    result[collection.id] = await Promise.all((await collection.listDocuments()).map(async child => [child.id, await dump(child)]));
  }
  return result;
}
async function seed(): Promise<void> {
  await auth.createUser({ uid: "A", email: "a@example.test", password: "local-synthetic-password" });
  await auth.createUser({ uid: "B", email: "b@example.test", password: "local-synthetic-password" });
  for (const uid of ["A", "B"]) {
    const root = db.doc(`users/${uid}`);
    await root.set({ uid, nickname: `synthetic-${uid}` });
    for (const collection of ["prayers", "prayerWritingRecords", "prayerTopics", "qtRecords", "writingRecords", "writingPlans", "verseLists", "likedVerses"]) {
      await root.collection(collection).doc("record").set({ ownerUserId: uid, text: `synthetic-${uid}` });
    }
    await root.collection("prayers").doc("tombstone").set({ ownerUserId: uid, deleted: true });
    await root.collection("writingPlans").doc("record").collection("days").doc("day").set({ ownerUserId: uid });
    await root.collection("verseLists").doc("record").collection("items").doc("item").set({ ownerUserId: uid });
    await root.collection("legacy").doc("missing-parent").collection("deep").doc("child").set({ fixture: uid });
  }
  await db.doc("communities/shared").set({ name: "synthetic", status: "active", timezone: "Asia/Seoul", memberCount: 2, createdBy: "B", updatedBy: "B" });
  for (const uid of ["A", "B"]) {
    await db.doc(`communities/shared/members/${uid}`).set({ uid, role: "member", status: "active" });
    const id = createHash("sha256").update(`shared|2026-12-02|${uid}`).digest("hex");
    await db.doc(`communities/shared/qtSubmissions/${id}`).set({ uid, displayName: uid, reflectionAnswer: `synthetic-${uid}` });
  }
}
test.beforeEach(async () => {
  for (const collection of await db.listCollections()) await db.recursiveDelete(collection);
  const users = await auth.listUsers();
  if (users.users.length) await auth.deleteUsers(users.users.map(user => user.uid));
  receipt = randomBytes(32).toString("hex");
  await seed();
});
test.after(async () => { await db.terminate(); await deleteApp(app); });

test("only authenticated, recently reauthenticated self requests are accepted; UID injection denied", async () => {
  await denied(requestDeletionCore(db, auth, null, { confirm: true, receiptToken: receipt }), "unauthenticated");
  for (const token of [{}, { auth_time: 0 }, { auth_time: Date.now() / 1000 + 3600 }]) {
    await denied(requestDeletionCore(db, auth, { uid: "A", token }, { confirm: true, receiptToken: receipt }), "unauthenticated");
  }
  await denied(requestDeletionCore(db, auth, caller(), { confirm: true, receiptToken: receipt, uid: "B" }), "invalid-argument");
  assert.equal((await db.collection(FENCES).get()).size, 0);
  assert.equal((await db.collection(JOBS).get()).size, 0);
});
test("parallel repeated requests have one job; private status always requires a saved receipt and rejects foreign authenticated sessions", async () => {
  const jobs = await Promise.all([request(), request(), request()]);
  assert.equal(new Set(jobs.map(job => job.jobId)).size, 1);
  assert.equal((await db.collection(JOBS).get()).size, 1);
  const jobId = jobs[0].jobId;
  await denied(deletionStatusCore(db, caller("B"), { jobId }), "permission-denied");
  await denied(deletionStatusCore(db, caller("A"), { jobId }), "permission-denied");
  await denied(deletionStatusCore(db, caller("A"), { jobId, receiptToken: randomBytes(32).toString("hex") }), "permission-denied");
  await denied(deletionStatusCore(db, caller("B"), { jobId, receiptToken: receipt }), "permission-denied");
  assert.equal((await deletionStatusCore(db, caller("A"), { jobId, receiptToken: receipt })).status, "queued");
  await denied(deletionStatusCore(db, null, { jobId, receiptToken: randomBytes(32).toString("hex") }), "permission-denied");
  assert.equal((await deletionStatusCore(db, null, { jobId, receiptToken: receipt })).status, "queued");
});
test("complete recursive deletion removes nested/orphan data and tombstones; B and community stay intact", async () => {
  // Misleading body ownership never makes a B-path document a deletion target.
  await db.doc("users/B/qtRecords/ambiguous-body").set({ ownerUserId: "A", text: "B-path-preserved" });
  const beforeB = await dump(db.doc("users/B"));
  const beforeBMember = (await db.doc("communities/shared/members/B").get()).data();
  const bSubmission = (await db.collectionGroup("qtSubmissions").where("uid", "==", "B").get()).docs[0];
  const beforeSubmission = bSubmission.data();
  const job = await request();
  assert.equal(await runDeletionJob(db, auth, job.jobId), "completed");
  assert.equal((await db.doc("users/A").get()).exists, false);
  assert.equal((await db.doc("users/A").listCollections()).length, 0);
  assert.equal((await db.doc("communities/shared/members/A").get()).exists, false);
  assert.equal((await db.collectionGroup("qtSubmissions").where("uid", "==", "A").get()).size, 0);
  assert.equal((await db.doc("communities/shared").get()).get("memberCount"), 1);
  assert.deepEqual(await dump(db.doc("users/B")), beforeB);
  assert.deepEqual((await db.doc("communities/shared/members/B").get()).data(), beforeBMember);
  assert.deepEqual((await bSubmission.ref.get()).data(), beforeSubmission);
  await missing("A"); assert.equal((await auth.getUser("B")).uid, "B");
  assert.equal((await deletionStatusCore(db, null, { jobId: job.jobId, receiptToken: receipt })).status, "completed");
  assert.equal(await runDeletionJob(db, auth, job.jobId), "busy");
  assert.equal((await db.doc("communities/shared").get()).get("memberCount"), 1);
});
test("failure before personal deletion keeps Auth; scheduled retry resumes without a client", async () => {
  const job = await request();
  assert.equal(await runDeletionJob(db, auth, job.jobId, { beforeStep: async step => { if (step === "personal") throw new Error("injected failure"); } }), "retryable");
  assert.equal((await auth.getUser("A")).uid, "A");
  assert.equal((await db.doc("users/A").get()).exists, true);
  assert.equal((await db.doc(`${JOBS}/${job.jobId}`).get()).get("step"), "personal");
  await db.doc(`${JOBS}/${job.jobId}`).update({ nextAttemptAt: Timestamp.fromMillis(0) });
  await retryDueDeletionJobs(db, auth);
  await missing("A");
  assert.equal((await db.doc(`${JOBS}/${job.jobId}`).get()).get("status"), "completed");
});
test("crash after recursive deletion safely repeats cleanup and does not decrement membership twice", async () => {
  const job = await request();
  assert.equal(await runDeletionJob(db, auth, job.jobId, { afterStep: async step => { if (step === "personal") throw new Error("crash"); } }), "retryable");
  assert.equal((await auth.getUser("A")).uid, "A");
  assert.equal((await db.doc("users/A").get()).exists, false);
  assert.equal(await resume(job.jobId), "completed");
  assert.equal((await db.doc("communities/shared").get()).get("memberCount"), 1);
});
test("Auth deletion failure is retryable after verified cleanup", async () => {
  const job = await request();
  const failing = new Proxy(auth, { get(target, key) {
    if (key === "deleteUser") return async () => { throw new Error("injected Auth outage"); };
    const value = Reflect.get(target, key); return typeof value === "function" ? value.bind(target) : value;
  }});
  assert.equal(await runDeletionJob(db, failing, job.jobId), "retryable");
  assert.equal((await auth.getUser("A")).uid, "A");
  assert.equal((await db.doc(`${JOBS}/${job.jobId}`).get()).get("step"), "auth");
  assert.equal(await resume(job.jobId), "completed");
});
test("crash after successful Auth deletion can finish from its persistent checkpoint", async () => {
  const job = await request();
  assert.equal(await runDeletionJob(db, auth, job.jobId, { afterStep: async step => { if (step === "auth") throw new Error("lost acknowledgement"); } }), "retryable");
  await missing("A");
  assert.equal(await resume(job.jobId), "completed");
});
test("concurrent workers use one lease and an expired lease can be recovered after process loss", async () => {
  const job = await request(); let release!: () => void; let entered!: () => void;
  const gate = new Promise<void>(resolve => { release = resolve; });
  const ready = new Promise<void>(resolve => { entered = resolve; });
  const first = runDeletionJob(db, auth, job.jobId, { beforeStep: async step => { if (step === "policy") { entered(); await gate; } } });
  await ready;
  assert.equal(await runDeletionJob(db, auth, job.jobId), "busy");
  release(); assert.equal(await first, "completed");
  assert.equal((await db.doc(`${JOBS}/${job.jobId}`).get()).get("attempts"), 1);
});
test("expired running job is recovered by sweep, with no new deletion request", async () => {
  const job = await request();
  await db.doc(`${JOBS}/${job.jobId}`).update({ status: "running", leaseToken: "dead-process", leaseExpiresAt: Timestamp.fromMillis(0), nextAttemptAt: Timestamp.fromMillis(0) });
  await retryDueDeletionJobs(db, auth);
  await missing("A");
});
test("unresolved leader/admin and shared-content policies hold before destructive actions", async () => {
  await db.doc("communities/shared/members/A").update({ role: "leader" });
  await db.doc("communities/shared").update({ primaryLeaderUid: "A" });
  await db.doc("dailyQuietTimes/authored").set({ createdBy: "A", updatedBy: "A", body: "synthetic" });
  await db.doc("communityInvites/authored").set({ createdBy: "A" });
  const before = await dump(db.doc("users/A"));
  const job = await request();
  assert.equal(await runDeletionJob(db, auth, job.jobId), "blocked_policy");
  const held = (await db.doc(`${JOBS}/${job.jobId}`).get()).data() as DeletionJob;
  for (const kind of ["community_role_policy", "community_metadata_policy", "shared_qt_content_policy", "invite_retention_policy"]) {
    assert.ok(held.blockers.some(blocker => blocker.kind === kind));
  }
  assert.deepEqual(await dump(db.doc("users/A")), before);
  assert.equal((await auth.getUser("A")).uid, "A");
  assert.equal((await db.doc("communities/shared/members/A").get()).exists, true);
});
test("ambiguous membership identity is held, never deleting another member by body UID", async () => {
  await db.doc("communities/shared/members/B").update({ uid: "A" });
  const job = await request();
  assert.equal(await runDeletionJob(db, auth, job.jobId), "blocked_policy");
  assert.equal((await db.doc("communities/shared/members/B").get()).exists, true);
  assert.equal((await auth.getUser("A")).uid, "A");
});
test("residual data injected after cleanup prevents early Auth deletion and is cleaned on retry", async () => {
  const job = await request();
  assert.equal(await runDeletionJob(db, auth, job.jobId, { afterStep: async step => {
    if (step === "personal") await db.doc("users/A/legacy/late-admin-write").set({ injected: true });
  }}), "retryable");
  assert.equal((await auth.getUser("A")).uid, "A");
  assert.equal((await db.doc(`${JOBS}/${job.jobId}`).get()).get("step"), "memberships");
  assert.equal(await resume(job.jobId), "completed");
});
test("acceptance fence orders in-flight commits and rejects stale writes after acceptance", async () => {
  const target = db.doc("users/A/qtRecords/delayed"); let release!: () => void; let entered!: () => void; let first = true;
  const gate = new Promise<void>(resolve => { release = resolve; }); const ready = new Promise<void>(resolve => { entered = resolve; });
  const pending = db.runTransaction(async transaction => {
    await requireActiveAccounts(db, transaction, ["A"]);
    if (first) { first = false; entered(); await gate; }
    transaction.set(target, { stale: true });
  }, { readOnly: false, maxAttempts: 3 });
  // The server transaction holds a read lock. Allow its commit, then acceptance
  // acquires the fence lock; acceptance is the linearization point, not UI tap.
  await ready;
  const acceptance = request(); release();
  await pending; const job = await acceptance;
  await denied(db.runTransaction(async transaction => { await requireActiveAccounts(db, transaction, ["A"]); transaction.set(target, { stale: true }); }), "failed-precondition");
  assert.equal(await runDeletionJob(db, auth, job.jobId), "completed");
  assert.equal((await target.get()).exists, false);
});
test("all existing Admin SDK write endpoints and role targets reject a deleting account", async () => {
  await db.doc("communities/shared/members/A").update({ role: "admin" });
  await db.doc("communities/shared/members/B").update({ role: "admin" });
  const code = "VGABCDEFGHABCDEFGH"; const inviteId = hashInviteCode(code);
  await db.doc(`communityInvites/${inviteId}`).set({ communityId: "shared", createdBy: "B", status: "active", useCount: 0, createdAt: Timestamp.now(), updatedAt: Timestamp.now() });
  await request();
  for (const operation of [
    () => createCommunityInviteCore(db, caller(), { communityId: "shared" }),
    () => revokeCommunityInviteCore(db, caller(), { inviteId }),
    () => regenerateCommunityInviteCore(db, caller(), { inviteId }),
    () => redeemCommunityInviteCore(db, caller(), { code }),
    () => setCommunityMemberRoleCore(db, caller(), { communityId: "shared", targetUid: "B", role: "member" }),
    () => setCommunityMemberRoleCore(db, caller("B", { admin: true }), { communityId: "shared", targetUid: "A", role: "member" }),
    () => submitCommunityQTCore(db, caller(), { communityId: "shared", dateKey: "2026-12-02", contentId: "2026-12-02", contentVersion: 1, reflectionAnswer: "", applicationText: "" }),
    () => getMyCommunitiesCore(db, caller())
  ]) await denied(operation(), "failed-precondition");
});


test("recent but revoked authentication cannot initiate deletion", async () => {
  const record = await auth.getUser("A");
  const validAfter = Math.floor(Date.parse(record.tokensValidAfterTime ?? record.metadata.creationTime) / 1000);
  await denied(requestDeletionCore(db, auth, { uid: "A", token: { auth_time: validAfter - 1 } }, { confirm: true, receiptToken: receipt }), "unauthenticated");
  assert.equal((await db.doc(`${FENCES}/A`).get()).exists, false);
});

test("scheduled backoff is respected and a fresh explicit repeat request keeps its checkpoint", async () => {
  const job = await request();
  assert.equal(await runDeletionJob(db, auth, job.jobId, { beforeStep: async step => { if (step === "personal") throw new Error("network failure"); } }), "retryable");
  assert.equal(await runDeletionJob(db, auth, job.jobId), "busy");
  const repeated = await request();
  assert.equal(repeated.jobId, job.jobId);
  assert.equal(repeated.step, "personal");
  assert.equal(await runDeletionJob(db, auth, job.jobId), "completed");
});


test("partially failed recursive delete with a missing parent is recoverable without early Auth deletion", async () => {
  const job = await request();
  const partialDB = new Proxy(db, { get(target, key) {
    if (key === "recursiveDelete") return async () => {
      await db.doc("users/A").delete();
      await db.doc("users/A/qtRecords/record").delete();
      throw new Error("injected connection loss mid traversal");
    };
    const value = Reflect.get(target, key); return typeof value === "function" ? value.bind(target) : value;
  }});
  assert.equal(await runDeletionJob(partialDB, auth, job.jobId), "retryable");
  assert.equal((await auth.getUser("A")).uid, "A");
  assert.equal((await db.doc("users/A").get()).exists, false);
  assert.equal((await db.doc("users/A/verseLists/record/items/item").get()).exists, true);
  assert.equal(await resume(job.jobId), "completed");
  assert.equal((await db.doc("users/A").listCollections()).length, 0);
});

test("an old worker continuation cannot overwrite a replacement worker's completion", async () => {
  const job = await request(); let release!: () => void; let entered!: () => void;
  const gate = new Promise<void>(resolve => { release = resolve; });
  const ready = new Promise<void>(resolve => { entered = resolve; });
  const old = runDeletionJob(db, auth, job.jobId, { beforeStep: async step => {
    if (step === "policy") { entered(); await gate; }
  }});
  await ready;
  await db.doc(`${JOBS}/${job.jobId}`).update({ leaseExpiresAt: Timestamp.fromMillis(0), nextAttemptAt: Timestamp.fromMillis(0) });
  assert.equal(await runDeletionJob(db, auth, job.jobId), "completed");
  release();
  assert.equal(await old, "busy");
  const final = await db.doc(`${JOBS}/${job.jobId}`).get();
  assert.equal(final.get("status"), "completed");
  assert.equal(final.get("attempts"), 2);
});

test("V2 client identifier survives lost acknowledgement, Auth deletion and anonymous relaunch status recovery", async () => {
  const requestId = '01234567-89ab-4cde-8fab-0123456789ab';
  const result = await requestDeletionCore(db, auth, caller(), { confirm: true, receiptToken: receipt, requestId });
  assert.equal(result.jobId, requestId);
  // Simulate the app never saving/using result. Only the pre-dispatch ID and receipt remain.
  assert.equal(await runDeletionJob(db, auth, requestId), 'completed');
  await missing('A');
  const recovered = await deletionStatusCore(db, null, { jobId: requestId, receiptToken: receipt });
  assert.equal(recovered.status, 'completed');
  const encoded = JSON.stringify(recovered);
  for (const privateKey of ['uid', 'receiptHash', 'authCreationTime', 'attempts']) assert.ok(!(privateKey in recovered));
  assert.ok(!encoded.includes(receipt));
});
test("V2 known policy hold is rejected before a fence or deletion job is created", async () => {
  await db.doc('communities/shared/members/A').update({ role: 'leader' });
  await denied(requestDeletionCore(db, auth, caller(), { confirm: true, receiptToken: receipt, requestId: '11234567-89ab-4cde-8fab-0123456789ab' }), 'failed-precondition');
  assert.equal((await db.doc(`${FENCES}/A`).get()).exists, false);
  assert.equal((await db.collection(JOBS).get()).size, 0);
  assert.equal((await auth.getUser('A')).uid, 'A');
});
test("wrong receipts are throttled without locking out a legitimate recovery receipt", async () => {
  const job = await request();
  for (let n=0;n<20;n++) await denied(deletionStatusCore(db, null, { jobId: job.jobId, receiptToken: randomBytes(32).toString('hex') }), 'permission-denied');
  await denied(deletionStatusCore(db, null, { jobId: job.jobId, receiptToken: randomBytes(32).toString('hex') }), 'resource-exhausted');
  assert.equal((await deletionStatusCore(db, null, { jobId: job.jobId, receiptToken: receipt })).status, 'queued');
});
test("V2 request identifier collision never transfers ownership or deletes another account", async () => {
  const requestId = '21234567-89ab-4cde-8fab-0123456789ab';
  await requestDeletionCore(db, auth, caller(), { confirm: true, receiptToken: receipt, requestId });
  await auth.createUser({uid:'C',email:'c@example.test',password:'local-synthetic-password'});
  await denied(requestDeletionCore(db, auth, caller('C'), { confirm: true, receiptToken: randomBytes(32).toString('hex'), requestId }), 'already-exists');
  assert.equal((await db.doc(`${FENCES}/C`).get()).exists, false);
  assert.equal((await db.doc(`${JOBS}/${requestId}`).get()).get('uid'), 'A');
  assert.equal((await auth.getUser('C')).uid, 'C');
});
test("policy discovered after partial cleanup keeps its checkpoint and never deletes Auth", async () => {
  const job=await request();
  assert.equal(await runDeletionJob(db,auth,job.jobId,{afterStep:async step=>{
    if(step==='memberships') await db.doc('dailyQuietTimes/policy-later').set({createdBy:'A',updatedBy:'A'});
  }}),'blocked_policy');
  assert.equal((await auth.getUser('A')).uid,'A');
  assert.equal((await db.doc(`${FENCES}/A`).get()).exists,true);
  assert.equal((await db.doc('users/A').get()).exists,true);
});


test("receipt lookup expires 30 days after completion, never extends through polling or retries", async () => {
  const job = await request();
  const issuedBefore = Date.now() - 90 * 24 * 60 * 60 * 1000;
  await db.collection(JOBS).doc(job.jobId).update({createdAt: Timestamp.fromMillis(issuedBefore)});
  assert.equal((await deletionStatusCore(db, null, {jobId:job.jobId,receiptToken:receipt})).status,"queued");
  assert.equal(await runDeletionJob(db,auth,job.jobId),"completed");
  const ref=db.collection(JOBS).doc(job.jobId);
  const finished=(await ref.get()).get("completedAt") as Timestamp;
  const expiry=finished.toMillis()+RECEIPT_RECOVERY_MS;
  assert.equal((await deletionStatusCore(db,null,{jobId:job.jobId,receiptToken:receipt},expiry-1)).status,"completed");
  await denied(deletionStatusCore(db,null,{jobId:job.jobId,receiptToken:receipt},expiry),"permission-denied");
  await denied(deletionStatusCore(db,caller("A"),{jobId:job.jobId,receiptToken:receipt},expiry),"permission-denied");
  assert.equal((await ref.get()).get("completedAt").toMillis(),finished.toMillis());
  assert.equal((await db.collection(FENCES).doc("A").get()).exists,true);
  assert.equal((await auth.getUser("B")).uid,"B");
});
test("malformed/missing completion metadata and credential digests fail closed without secrets",async()=>{
  const job=await request();const ref=db.collection(JOBS).doc(job.jobId);
  for(const receiptToken of [undefined,"", "not-a-token", "F".repeat(64)]) {
    await denied(deletionStatusCore(db,caller("A"),{jobId:job.jobId,receiptToken}),"permission-denied");
  }
  await ref.update({receiptHash:"broken"});
  await denied(deletionStatusCore(db,null,{jobId:job.jobId,receiptToken:receipt}),"permission-denied");
  await ref.update({receiptHash:createHash("sha256").update(receipt).digest("hex"),status:"completed",step:"complete"});
  await denied(deletionStatusCore(db,null,{jobId:job.jobId,receiptToken:receipt}),"permission-denied");
  await ref.update({completedAt:Timestamp.fromMillis(Date.now()+60000)});
  await denied(deletionStatusCore(db,null,{jobId:job.jobId,receiptToken:receipt}),"permission-denied");
});
