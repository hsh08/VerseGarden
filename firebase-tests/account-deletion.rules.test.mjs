import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
import test from 'node:test';
import { initializeTestEnvironment, assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { doc, collection, getDoc, getDocs, setDoc, updateDoc, deleteDoc, Timestamp } from 'firebase/firestore';
assert.match(process.env.FIRESTORE_EMULATOR_HOST ?? '', /^(127\.0\.0\.1|localhost):\d+$/);
let env;
const paths = ['users/A', ...['prayers','prayerTopics','prayerWritingRecords','qtRecords','writingRecords','writingPlans','verseLists','likedVerses'].map(c=>`users/A/${c}/record`), 'users/A/writingPlans/record/days/day','users/A/verseLists/record/items/item'];
test.before(async()=>{env=await initializeTestEnvironment({projectId:'demo-vg-deletion-rules',firestore:{host:'127.0.0.1',port:Number(process.env.FIRESTORE_EMULATOR_PORT),rules:readFileSync(new URL('../firestore.rules',import.meta.url),'utf8')}})});
test.after(async()=>env.cleanup());
test.beforeEach(async()=>{
 await env.clearFirestore();
 await env.withSecurityRulesDisabled(async context=>{
  const db=context.firestore();
  for(const path of paths)await setDoc(doc(db,path),{ownerUserId:'A',text:'synthetic'});
  await setDoc(doc(db,'users/B/qtRecords/record'),{text:'B'});
  await setDoc(doc(db,'accountDeletionFences/A'),{jobId:'fixture',state:'deleting'});
  await setDoc(doc(db,'accountDeletionJobs/fixture'),{uid:'A',receiptHash:'not-readable'});
 });
});
test('old A token and a second A device cannot read, edit, delete or recreate any personal path after acceptance',async()=>{
 for(const device of ['device-one','device-two']){
  const db=env.authenticatedContext('A',{device}).firestore();
  for(const path of paths){
   await assertFails(getDoc(doc(db,path)));
   await assertFails(setDoc(doc(db,path),{ownerUserId:'A',stale:true}));
   await assertFails(updateDoc(doc(db,path),{stale:true}));
   await assertFails(deleteDoc(doc(db,path)));
  }
  await assertFails(getDocs(collection(db,'users/A/qtRecords')));
  await assertFails(setDoc(doc(db,'users/A/qtRecords/recreated'),{stale:true}));
 }
});
test('B remains operational; clients including admin cannot remove fences or forge job status',async()=>{
 const b=env.authenticatedContext('B').firestore();
 assert.equal((await assertSucceeds(getDoc(doc(b,'users/B/qtRecords/record')))).data().text,'B');
 await assertSucceeds(setDoc(doc(b,'users/B/qtRecords/new'),{text:'B-new'}));
 for(const client of [env.authenticatedContext('A').firestore(),env.authenticatedContext('B',{admin:true}).firestore(),env.unauthenticatedContext().firestore()]){
  await assertFails(deleteDoc(doc(client,'accountDeletionFences/A')));
  await assertFails(setDoc(doc(client,'accountDeletionJobs/fixture'),{status:'completed'}));
  await assertFails(getDoc(doc(client,'accountDeletionJobs/fixture')));
 }
 await assertSucceeds(getDoc(doc(env.authenticatedContext('A').firestore(),'accountDeletionFences/A')));
 await assertFails(getDoc(doc(b,'accountDeletionFences/A')));
});
test('platform admin cannot re-add a deleting member and deleting admin has no global/private bypass',async()=>{
 const admin=env.authenticatedContext('B',{admin:true}).firestore();
 await env.withSecurityRulesDisabled(async context=>{
  await setDoc(doc(context.firestore(),'communities/shared'),{name:'fixture'});
 });
 await assertFails(setDoc(doc(admin,'communities/shared/members/A'),{uid:'A',role:'member',status:'active',joinedAt:Timestamp.now(),updatedAt:Timestamp.now()}));
 const deletedAdmin=env.authenticatedContext('A',{admin:true}).firestore();
 await assertFails(getDoc(doc(deletedAdmin,'communities/shared')));
 await assertFails(getDoc(doc(deletedAdmin,'users/B/qtRecords/record')));
});
