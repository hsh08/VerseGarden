import assert from 'node:assert/strict';
import { randomBytes, randomUUID, createHash } from 'node:crypto';
import { createRequire } from 'node:module';
import { initializeApp, deleteApp } from 'firebase/app';
import { getAuth, connectAuthEmulator, createUserWithEmailAndPassword, signInWithEmailAndPassword } from 'firebase/auth';
import { getFirestore, connectFirestoreEmulator, doc, collection, setDoc, getDocFromServer, getDocsFromServer, terminate } from 'firebase/firestore';
import { getFunctions, connectFunctionsEmulator, httpsCallable } from 'firebase/functions';
const require = createRequire(new URL('../functions/package.json',import.meta.url));
const { initializeApp: adminInitialize, deleteApp: adminDelete } = require('firebase-admin/app');
const { getAuth: adminAuth } = require('firebase-admin/auth');
const { getFirestore: adminFirestore } = require('firebase-admin/firestore');
assert.equal(process.env.FIRESTORE_EMULATOR_HOST,'127.0.0.1:38080');
assert.equal(process.env.FIREBASE_AUTH_EMULATOR_HOST,'127.0.0.1:39099');
const projectId='demo-versegarden-deletion-phase1';
const admin=adminInitialize({projectId},'deletion-e2e-admin'), server=adminFirestore(admin), users=adminAuth(admin);
const clients=[];
function client(name){
 const app=initializeApp({projectId,apiKey:'emulator-only',appId:'1:1:web:delete-qa'},name);
 const auth=getAuth(app);connectAuthEmulator(auth,'http://127.0.0.1:39099',{disableWarnings:true});
 const db=getFirestore(app);connectFirestoreEmulator(db,'127.0.0.1',38080);
 const functions=getFunctions(app,'us-central1');connectFunctionsEmulator(functions,'127.0.0.1',35001);
 const c={app,auth,db,functions};clients.push(c);return c;
}
const suffix=randomBytes(6).toString('hex'), password='synthetic-emulator-only-password';
const denied=(promise,code)=>assert.rejects(promise,error=>error.code===code);
const a=client('A'), b=client('B'), second=client('second-A-device'), statusClient=client('receipt-only');
try{
 const email=`deletion-A-${suffix}@example.test`;
 const au=(await createUserWithEmailAndPassword(a.auth,email,password)).user;
 const bu=(await createUserWithEmailAndPassword(b.auth,`deletion-B-${suffix}@example.test`,password)).user;
 await signInWithEmailAndPassword(second.auth,email,password);
 for(const [c,u] of [[a,au],[b,bu]]){
  await setDoc(doc(c.db,'users',u.uid),{uid:u.uid,nickname:'synthetic'});
  for(const coll of ['prayers','prayerWritingRecords','prayerTopics','qtRecords','writingRecords','writingPlans','verseLists','likedVerses']){
   await setDoc(doc(c.db,'users',u.uid,coll,'fixture'),{ownerUserId:u.uid,synthetic:true});
  }
  await setDoc(doc(c.db,'users',u.uid,'writingPlans','fixture','days','day'),{ownerUserId:u.uid});
  await setDoc(doc(c.db,'users',u.uid,'verseLists','fixture','items','item'),{ownerUserId:u.uid});
 }
 const communityId='e2e-'+suffix;
 await server.doc(`communities/${communityId}`).set({name:'synthetic',status:'active',timezone:'Asia/Seoul',memberCount:2,createdBy:bu.uid,updatedBy:bu.uid});
 for(const u of [au,bu]){
  await server.doc(`communities/${communityId}/members/${u.uid}`).set({uid:u.uid,role:'member',status:'active'});
  const key=createHash('sha256').update(`${communityId}:2026-12-02:${u.uid}`).digest('hex');
  await server.doc(`communities/${communityId}/qtSubmissions/${key}`).set({uid:u.uid,reflectionAnswer:'synthetic'});
 }
 const receiptToken=randomBytes(32).toString('hex');
 await denied(httpsCallable(b.functions,'requestAccountDeletion')({uid:au.uid,confirm:true,receiptToken}),'functions/invalid-argument');
 await denied(httpsCallable(statusClient.functions,'requestAccountDeletion')({confirm:true,receiptToken}),'functions/unauthenticated');
 const requestId=randomUUID();
 await httpsCallable(a.functions,'requestAccountDeletion')({confirm:true,receiptToken,requestId});
 await denied(httpsCallable(b.functions,'getAccountDeletionStatus')({jobId:requestId,receiptToken}),'functions/permission-denied');
 await denied(httpsCallable(a.functions,'getAccountDeletionStatus')({jobId:requestId}),'functions/permission-denied');

 // Discard the server acknowledgement; recovery uses only the pre-dispatch ID.
 const requested={jobId:requestId};
 assert.ok(requested.jobId);
 for(const old of [a,second]){
  await denied(setDoc(doc(old.db,'users',au.uid,'qtRecords','stale-callback'),{synthetic:true}),'permission-denied');
  await denied(getDocFromServer(doc(old.db,'users',au.uid,'qtRecords','fixture')),'permission-denied');
 }
 await denied(httpsCallable(b.functions,'getAccountDeletionStatus')({jobId:requested.jobId}),'functions/permission-denied');
 // The initiating client is gone; Firestore-triggered server processing must finish independently.
 await terminate(a.db);await deleteApp(a.app);clients.splice(clients.indexOf(a),1);
 let final;
 for(let attempt=0;attempt<150;attempt++){
  const response=await httpsCallable(statusClient.functions,'getAccountDeletionStatus')({jobId:requested.jobId,receiptToken});final=response.data;
  if(final.status==='completed')break;
  assert.notEqual(final.status,'blocked_policy',JSON.stringify(final));
  await new Promise(resolve=>setTimeout(resolve,200));
 }
 assert.equal(final.status,'completed',JSON.stringify(final));
 await assert.rejects(users.getUser(au.uid),error=>error.code==='auth/user-not-found');
 assert.equal((await server.doc(`users/${au.uid}`).get()).exists,false);
 assert.equal((await server.doc(`users/${au.uid}`).listCollections()).length,0);
 assert.equal((await server.doc(`communities/${communityId}/members/${au.uid}`).get()).exists,false);
 assert.equal((await server.collectionGroup('qtSubmissions').where('uid','==',au.uid).get()).size,0);
 for(const coll of ['prayers','prayerWritingRecords','prayerTopics','qtRecords','writingRecords','writingPlans','verseLists','likedVerses']){
  assert.equal((await getDocFromServer(doc(b.db,'users',bu.uid,coll,'fixture'))).exists(),true);
 }
 assert.equal((await server.doc(`users/${bu.uid}/writingPlans/fixture/days/day`).get()).exists,true);
 assert.equal((await server.doc(`users/${bu.uid}/verseLists/fixture/items/item`).get()).exists,true);
 assert.equal((await server.collectionGroup('qtSubmissions').where('uid','==',bu.uid).get()).size,1);
 assert.equal((await server.doc(`communities/${communityId}`).get()).get('memberCount'),1);
 await setDoc(doc(b.db,'users',bu.uid,'qtRecords','still-operational'),{synthetic:true});
 const again=client('reregister');const newUser=(await createUserWithEmailAndPassword(again.auth,email,password)).user;
 assert.notEqual(newUser.uid,au.uid);
 assert.equal((await getDocsFromServer(collection(again.db,'users',newUser.uid,'qtRecords'))).size,0);
 await denied(getDocFromServer(doc(again.db,'users',au.uid,'qtRecords','fixture')),'permission-denied');
 console.log('PASS actual SDK Auth login, callable acceptance, automatic Firestore-trigger worker, initiating app termination, second-device stale token denial, receipt-only completion, nested-data deletion, B preservation and same-email registration isolation');
 console.log(JSON.stringify({jobId:requested.jobId,status:final.status,attempts:final.attempts,projectId,realCloudAccess:false}));
}finally{
 for(const c of clients){await terminate(c.db);await deleteApp(c.app)}
 await server.terminate();await adminDelete(admin);
}
