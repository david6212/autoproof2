// Views per ACCOUNT: cars/{id}/viewers/{uid} and cars/{id}/stats/views move
// together or not at all, so one account can never be counted twice.
//
// Run: cd test/rules && npm test

import { readFileSync } from 'node:fs';
import {
  initializeTestEnvironment,
  assertSucceeds,
  assertFails,
} from '@firebase/rules-unit-testing';
import {
  doc, setDoc, getDoc, getDocs, deleteDoc, writeBatch, increment, Timestamp,
  collection, collectionGroup, query, where, serverTimestamp,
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

// Counting is paused in the shipped rules (17/12/2026). The design is tested
// with the switch on, so it is ready to resume; the pause is tested at the end.
const SHIPPED = readFileSync('../../firestore.rules', 'utf8');
const SWITCH = /(function viewCountingOn\(\) \{\s*return )(true|false);/;
if (!SWITCH.test(SHIPPED)) throw new Error('no viewCountingOn() in the rules');
const COUNTING = SHIPPED.replace(SWITCH, '$1true;');
const PAUSED = SHIPPED.replace(SWITCH, '$1false;');

const env = await initializeTestEnvironment({
  projectId: 'bonnetcheck-rules-test',
  firestore: {
    rules: COUNTING,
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
const as = (uid) => env.authenticatedContext(uid).firestore();
const buyer = as('buyer');
const second = as('second');
const seller = as(SELLER);
const views = (db, id) => doc(db, 'cars', id, 'stats', 'views');
const marker = (db, id, uid) => doc(db, 'cars', id, 'viewers', uid);
// Exactly what `ListingStatsRepository.addView` sends.
function add(db, id, uid, { by = 1, extra = {} } = {}) {
  const b = writeBatch(db);
  b.set(marker(db, id, uid), { uid, ...extra });
  b.set(views(db, id), { count: increment(by) }, { merge: true });
  return b.commit();
}
// And what account deletion sends.
function withdraw(db, id, uid, by = -1) {
  const b = writeBatch(db);
  b.delete(marker(db, id, uid));
  b.update(views(db, id), { count: increment(by) });
  return b.commit();
}
async function countIs(n) {
  const got = (await getDoc(views(seller, 'live'))).data().count;
  if (got !== n) throw new Error(`expected ${n}, got ${got}`);
}

await env.withSecurityRulesDisabled((ctx) =>
  setDoc(doc(ctx.firestore(), 'users', SELLER), { name: 'x' }));

await allowed('an account sees it has not been counted', () => getDoc(marker(buyer, 'live', 'buyer')));
await allowed('an account is counted', () => add(buyer, 'live', 'buyer'));
await allowed('another account is counted', () => add(second, 'live', 'second'));
await allowed('the seller reads two', () => countIs(2));

// ---- inflating it
await refused('the same account again', () => add(buyer, 'live', 'buyer'));
await refused('the number alone, without a marker', () =>
  setDoc(views(buyer, 'live'), { count: increment(1) }, { merge: true }));
await refused('a marker in somebody else\'s name', () => add(buyer, 'live', 'invented'));
await refused('one account worth a hundred', () => add(as('third'), 'live', 'third', { by: 100 }));
await refused('removing the marker and keeping the view', () => deleteDoc(marker(buyer, 'live', 'buyer')));
await refused('removing the marker while ADDING one', () => withdraw(buyer, 'live', 'buyer', 1));
await refused('a guest', () => add(guest, 'live', 'guest'));
await refused('a guest, number only', () =>
  setDoc(views(guest, 'live'), { count: increment(1) }, { merge: true }));
await refused('the seller counting themselves', () => add(seller, 'live', SELLER));
await refused('the seller writing the number', () => setDoc(views(seller, 'live'), { count: 500 }));
await refused('a sold listing', () => add(buyer, 'sold', 'buyer'));
await refused('a listing that does not exist', () => add(buyer, 'ghost', 'buyer'));
await refused('a marker without its number', () =>
  setDoc(marker(buyer, 'fresh', 'buyer'), { uid: 'buyer' }));
await refused('a first count of fifty', () => add(buyer, 'fresh', 'buyer', { by: 50 }));
await allowed('after all that it is still two', () => countIs(2));

// ---- who may know what
await refused('a marker with anything besides the uid', () =>
  add(buyer, 'fresh', 'buyer', { extra: { at: 1 } }));
await refused('the seller cannot list who looked', () =>
  getDocs(collection(seller, 'cars', 'live', 'viewers')));
await refused('nor open one marker', () => getDoc(marker(seller, 'live', 'buyer')));
await refused('a buyer cannot read the number', () => getDoc(views(buyer, 'live')));
await refused('nor a guest', () => getDoc(views(guest, 'live')));
await refused('nobody lists another account\'s views', () =>
  getDocs(query(collectionGroup(buyer, 'viewers'), where('uid', '==', 'second'))));
await refused('the seller cannot reset it while their account exists', () =>
  deleteDoc(views(seller, 'live')));

// ---- deletion
await allowed('a leaving account finds its marks and withdraws each', async () => {
  const snap = await getDocs(query(collectionGroup(buyer, 'viewers'), where('uid', '==', 'buyer')));
  if (snap.size !== 1) throw new Error(`found ${snap.size}`);
  await withdraw(buyer, 'live', 'buyer');
});
await allowed('and the number went down with it', () => countIs(1));
// Deleting the profile is not leaving (25/12/2026). Until that date these
// three lines WERE the exploit for the viewer list: a seller who had no
// intention of going anywhere deleted their own profile document, listed
// every account that had opened their listing, and signed back in to a
// profile the app rewrote for free. The marker holds only a uid — but
// `cars/*/notes` and `places/*/reviews` publish `authorUid` beside a public
// name, so a uid resolves to a person.
await allowed('a seller deletes their own profile, as anyone may', () =>
  deleteDoc(doc(seller, 'users', SELLER)));
await refused('and still cannot list who looked', () =>
  getDocs(collection(seller, 'cars', 'live', 'viewers')));
await refused('nor take the number down', () => deleteDoc(views(seller, 'live')));

await allowed('a leaving seller: the tombstone first', () =>
  setDoc(doc(seller, 'erasures', SELLER), { at: serverTimestamp() }));
await refused('the markers before the number', () => deleteDoc(marker(seller, 'live', 'second')));
await allowed('then the number', () => deleteDoc(views(seller, 'live')));
await allowed('then the markers', async () => {
  const snap = await getDocs(collection(seller, 'cars', 'live', 'viewers'));
  if (snap.size !== 1) throw new Error(`found ${snap.size}`);
  for (const d of snap.docs) await deleteDoc(d.ref);
});

await env.cleanup();

// ---- paused
const off = await initializeTestEnvironment({
  projectId: 'bonnetcheck-rules-test',
  firestore: { rules: PAUSED, host: '127.0.0.1', port: 8080 },
});
await off.clearFirestore();
await off.withSecurityRulesDisabled(async (ctx) => {
  const db = ctx.firestore();
  await setDoc(doc(db, 'cars', 'live'), {
    sellerId: SELLER, status: 'active', price: 1, createdAt: Timestamp.now(),
  });
  await setDoc(views(db, 'live'), { count: 1 });
  await setDoc(marker(db, 'live', 'buyer'), { uid: 'buyer' });
});
const offAs = (uid) => off.authenticatedContext(uid).firestore();
await refused('paused: an installed older app records nothing', () =>
  add(offAs('second'), 'live', 'second'));
await refused('paused: nor a marker alone', () =>
  setDoc(marker(offAs('second'), 'live', 'second'), { uid: 'second' }));
await allowed('paused: a leaving account still withdraws its view', () =>
  withdraw(offAs('buyer'), 'live', 'buyer'));
await off.cleanup();
const failed = results.filter((r) => !r.ok);
console.log(`\n${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length === 0 ? 0 : 1);
