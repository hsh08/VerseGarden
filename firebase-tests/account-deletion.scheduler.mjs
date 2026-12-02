// Invokes the exported scheduled handler locally; this does not emulate Cloud Scheduler delivery/IAM.
import assert from 'node:assert/strict';
import { randomBytes } from 'node:crypto';
import { createRequire } from 'node:module';
const require=createRequire(new URL('../functions/package.json',import.meta.url));
const {initializeApp,deleteApp}=require('firebase-admin/app');
const {getAuth}=require('firebase-admin/auth');
const {getFirestore,Timestamp}=require('firebase-admin/firestore');
assert.equal(process.env.FIRESTORE_EMULATOR_HOST,'127.0.0.1:38080');
assert.equal(process.env.FIREBASE_AUTH_EMULATOR_HOST,'127.0.0.1:39099');
const projectId='demo-vg-node22-scheduler';
const app=initializeApp({projectId});const db=getFirestore(app),auth=getAuth(app);
const {requestDeletionCore,runDeletionJob}=await import('../functions/lib/accountDeletion/engine.js');
const {retryAccountDeletions}=await import('../functions/lib/accountDeletion/functions.js');
assert.equal(typeof retryAccountDeletions.run,'function');
const caller=uid=>({uid,token:{auth_time:Math.floor(Date.now()/1000)}});
const event={jobName:'local-manual-scheduler-test',scheduleTime:new Date().toISOString()};
try{
 for(const collection of await db.listCollections())await db.recursiveDelete(collection);
 const users=await auth.listUsers();if(users.users.length)await auth.deleteUsers(users.users.map(u=>u.uid));
 for(const uid of ['scheduler-A','scheduler-B','policy-held']){
  await auth.createUser({uid,email:`${uid}@example.test`,password:'local-only-synthetic-password'});
  await db.doc(`users/${uid}`).set({uid,fixture:'synthetic'});
  await db.doc(`users/${uid}/qtRecords/fixture`).set({fixture:uid});
 }
 const job=await requestDeletionCore(db,auth,caller('scheduler-A'),{confirm:true,receiptToken:randomBytes(32).toString('hex')});
 assert.equal(await runDeletionJob(db,auth,job.jobId,{beforeStep:async step=>{if(step==='personal')throw new Error('injected local interruption')}}),'retryable');
 await db.doc(`accountDeletionJobs/${job.jobId}`).update({nextAttemptAt:Timestamp.fromMillis(0)});
 const originalEmulator=process.env.FUNCTIONS_EMULATOR;
 delete process.env.FUNCTIONS_EMULATOR;delete process.env.ACCOUNT_DELETION_ENABLED;
 await retryAccountDeletions.run(event);
 assert.equal((await db.doc(`accountDeletionJobs/${job.jobId}`).get()).get('status'),'retryable');
 process.env.FUNCTIONS_EMULATOR='true';
 await retryAccountDeletions.run(event);
 assert.equal((await db.doc(`accountDeletionJobs/${job.jobId}`).get()).get('status'),'completed');
 await assert.rejects(auth.getUser('scheduler-A'),error=>error.code==='auth/user-not-found');
 assert.equal((await db.doc('users/scheduler-A').listCollections()).length,0);
 assert.equal((await db.doc('users/scheduler-B/qtRecords/fixture').get()).get('fixture'),'scheduler-B');
 assert.equal((await auth.getUser('scheduler-B')).uid,'scheduler-B');
 await db.doc('communities/held').set({createdBy:'scheduler-B',updatedBy:'scheduler-B',memberCount:1});
 await db.doc('communities/held/members/policy-held').set({uid:'policy-held',role:'admin',status:'active'});
 const held=await requestDeletionCore(db,auth,caller('policy-held'),{confirm:true,receiptToken:randomBytes(32).toString('hex')});
 assert.equal(await runDeletionJob(db,auth,held.jobId),'blocked_policy');
 await retryAccountDeletions.run(event);
 assert.equal((await db.doc(`accountDeletionJobs/${held.jobId}`).get()).get('status'),'blocked_policy');
 assert.equal((await auth.getUser('policy-held')).uid,'policy-held');
 if(originalEmulator===undefined)delete process.env.FUNCTIONS_EMULATOR;else process.env.FUNCTIONS_EMULATOR=originalEmulator;
 console.log('PASS exported scheduled handler: production default disabled, due-checkpoint recovery without client, repeat idempotence, B preservation and policy hold preserved');
 console.log(JSON.stringify({node:process.version,projectId,cloudSchedulerDeliveryTested:false,realCloudAccess:false}));
}finally{await db.terminate();await deleteApp(app)}
