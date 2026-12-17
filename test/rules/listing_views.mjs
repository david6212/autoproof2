// The view counter at cars/{id}/stats/views: a bare number that moves by one,
// read by the seller alone.
//
// Run: cd test/rules && npm test

import { readFileSync } from 'node:fs';
import {
  initializeTestEnvironment,
  assertSucceeds,
  assertFails,
} from '@firebase/rules-unit-testing';
import {
  doc, setDoc, getDoc, deleteDoc, increment, Timestamp,
} from 'firebase/firestore';

const SELLER = 'seller-1';

const results = [];
function record(name, ok, detail = '') {
  results.push({ name, ok, detail });
  console.log(`${ok ? 'PASS' : 'FAIL'}  ${name}${detail ? ` — ${detail}` : ''}`);
}
async function allowed(name, run) {
  try { await assertSucceeds(run()); record(name, true); }
  catch (e) { record(name, false, `refused — ${e.message}`); }
}
async function refused(name, run) {
  try { await assertFails(run()); record(name, true); }
  catch (e) { record(name, false, `went through — ${e.message}`); }
}

const env = await initializeTestEnvironment({
  projectId: 'bonnetcheck-rules-test',
  firestore: {
    rules: readFileSync('../../firestore.rules', 'utf8'),
    host: '127.0.0.1',
    port: 8080,
  },
});

await env.clearFirestore();
await env.withSecurityRulesDisabled(async (ctx) => {
  const db = ctx.firestore();
  const listing = (status) => ({
    sellerId: SELLER, status, price: 50000, createdAt: Timestamp.now(),
    serviceCount: 0, hasDocumentedHistory: false,
  });
  await setDoc(doc(db, 'cars', 'live'), listing('active'));
  await setDoc(doc(db, 'cars', 'fresh'), listing('active'));
  await setDoc(doc(db, 'cars', 'sold'), listing('sold'));
});

const guest = env.unauthenticatedContext().firestore();
const buyer = env.authenticatedContext('buyer').firestore();
const seller = env.authenticatedContext(SELLER).firestore();
const views = (db, id) => doc(db, 'cars', id, 'stats', 'views');
// Exactly what `ListingStatsRepository.addView` sends.
const add = (db, id, by = 1) => setDoc(views(db, id), { count: increment(by) }, { merge: true });

await allowed('a guest opens the count at one', () => add(guest, 'live'));
await allowed('a signed-in buyer adds one', () => add(buyer, 'live'));
await refused('nobody adds a hundred', () => add(guest, 'live', 100));
await refused('nobody takes one away', () => add(guest, 'live', -1));
await refused('a first count of fifty', () => add(guest, 'fresh', 50));
await refused('the seller does not count their own visit', () => add(seller, 'live'));
await refused('a sold listing is not counted', () => add(guest, 'sold'));
await refused('a listing that does not exist is not counted', () => add(guest, 'ghost'));
await refused('nothing about WHO looked can be stored', () =>
  setDoc(views(buyer, 'live'), { count: increment(1), uid: 'buyer' }, { merge: true }));
await refused('no other document under stats', () =>
  setDoc(doc(guest, 'cars', 'live', 'stats', 'other'), { count: 1 }));

await allowed('the seller reads it, and it says two', async () => {
  const n = (await getDoc(views(seller, 'live'))).data().count;
  if (n !== 2) throw new Error(`expected 2, got ${n}`);
});
await allowed('the seller reads a count nobody started', () => getDoc(views(seller, 'fresh')));
await refused('a buyer cannot read it', () => getDoc(views(buyer, 'live')));
await refused('nor a guest', () => getDoc(views(guest, 'live')));
await refused('a buyer cannot delete it', () => deleteDoc(views(buyer, 'live')));
await allowed('the seller can, so account deletion reaches it', () => deleteDoc(views(seller, 'live')));

await env.cleanup();
const failed = results.filter((r) => !r.ok);
console.log(`\n${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length === 0 ? 0 : 1);
