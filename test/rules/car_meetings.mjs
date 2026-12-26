// Meetings to see a car: cars/{id}/meetings/{buyer} and the public number in
// cars/{id}/stats/meetings. Both people agree, one buyer is one meeting, and
// the seller cannot take a past one back.
//
// Run: cd test/rules && npm test

import { readFileSync } from 'node:fs';
import {
  initializeTestEnvironment, assertSucceeds, assertFails,
} from '@firebase/rules-unit-testing';
import {
  doc, setDoc, getDoc, getDocs, deleteDoc, collection, writeBatch, increment,
  Timestamp, serverTimestamp,
} from 'firebase/firestore';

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
    host: '127.0.0.1', port: 8080,
  },
});
await env.clearFirestore();

const DAY = 86400000;
const inDays = (n) => Timestamp.fromMillis(Date.now() + n * DAY);
const as = (uid) => env.authenticatedContext(uid).firestore();
const guest = env.unauthenticatedContext().firestore();
const admin = (run) => env.withSecurityRulesDisabled((c) => run(c.firestore()));
const m = (db, buyer, car = 'live') => doc(db, 'cars', car, 'meetings', buyer);
const n = (db, car = 'live') => doc(db, 'cars', car, 'stats', 'meetings');
const pointer = (db, car = 'live') => doc(db, 'cars', car, 'private', 'lastMeeting');

const talk = (db, car, buyer) => setDoc(doc(db, 'chats', `${car}_${buyer}`), {
  participants: [buyer, 'seller'], buyerId: buyer, sellerId: 'seller', carId: car,
});
await admin(async (db) => {
  for (const [id, status] of [['live', 'active'], ['sold', 'sold'], ['other', 'active']]) {
    await setDoc(doc(db, 'cars', id), {
      sellerId: 'seller', status, price: 1, createdAt: Timestamp.now(),
    });
  }
  for (const b of ['ana', 'ben', 'gil', 'dan']) await talk(db, 'live', b);
  await talk(db, 'sold', 'ana');
});

// Exactly what `MeetingRepository` sends.
const propose = (uid, buyer, { at = inDays(2), car = 'live', extra = {} } = {}) =>
  setDoc(m(as(uid), buyer, car), {
    at, status: 'proposed', proposedBy: uid, by: uid, updatedAt: serverTimestamp(), ...extra,
  });
async function current(buyer, car = 'live') {
  let d;
  await admin(async (db) => { d = (await getDoc(m(db, buyer, car))).data(); });
  return d;
}
async function move(uid, buyer, status, { step = 0, name = buyer, car = 'live', at } = {}) {
  const was = await current(buyer, car);
  const db = as(uid);
  const b = writeBatch(db);
  b.set(m(db, buyer, car), {
    at: at ?? was.at, status, proposedBy: was.proposedBy, by: uid, updatedAt: serverTimestamp(),
  });
  if (step !== 0) {
    b.set(n(db, car), { count: increment(step) }, { merge: true });
    if (uid === 'seller' && name) b.set(pointer(db, car), { buyerId: name });
  }
  return b.commit();
}
async function countIs(want) {
  const got = (await getDoc(n(guest))).data()?.count ?? 0;
  if (got !== want) throw new Error(`expected ${want}, got ${got}`);
}
const setPast = (buyer) => admin((db) =>
  setDoc(m(db, buyer), { at: inDays(-1) }, { merge: true }));

// ---- proposing
await allowed('a buyer proposes a time', () => propose('ana', 'ana'));
await allowed('the seller reads it', () => getDoc(m(as('seller'), 'ana')));
await refused('another buyer does not', () => getDoc(m(as('ben'), 'ana')));
await refused('nor a guest', () => getDoc(m(guest, 'ana')));
await refused('nobody lists who is coming, not even the seller', () =>
  getDocs(collection(as('seller'), 'cars', 'live', 'meetings')));
await allowed('a proposal does not count yet', () => countIs(0));
await refused('without a conversation', () => propose('stranger', 'stranger'));
await refused('in somebody else\'s name', () => propose('ben', 'ana'));
await refused('a time that has passed', () => propose('ben', 'ben', { at: inDays(-1) }));
await refused('half a year from now', () => propose('ben', 'ben', { at: inDays(180) }));
await refused('a sold car', () => propose('ana', 'ana', { car: 'sold' }));
await refused('the seller with themselves', () => propose('seller', 'seller'));
await refused('anything beside the meeting', () => propose('ben', 'ben', { extra: { phone: '05' } }));

// ---- agreeing
await refused('whoever proposed cannot also agree', () => move('ana', 'ana', 'agreed', { step: 1 }));
await refused('agreeing without counting', () => move('seller', 'ana', 'agreed'));
await refused('one meeting worth ten', () => move('seller', 'ana', 'agreed', { step: 10 }));
await refused('agreeing to another time than the one proposed', () =>
  move('seller', 'ana', 'agreed', { step: 1, at: inDays(5) }));
await refused('without naming the meeting', () => move('seller', 'ana', 'agreed', { step: 1, name: null }));
await allowed('the seller agrees', () => move('seller', 'ana', 'agreed', { step: 1 }));
await allowed('and anybody can read one', () => countIs(1));
await refused('agreeing twice', () => move('seller', 'ana', 'agreed', { step: 1 }));
await refused('a new proposal over an agreed one', () => propose('ana', 'ana'));
await allowed('the seller proposes to another buyer', () => propose('seller', 'ben'));
await allowed('who asks for a different time', () => propose('ben', 'ben', { at: inDays(3) }));
await allowed('and the seller agrees', () => move('seller', 'ben', 'agreed', { step: 1 }));
await allowed('a third, agreed by the buyer', async () => {
  await propose('seller', 'gil');
  await move('gil', 'gil', 'agreed', { step: 1 });
});
await allowed('three people', () => countIs(3));

// ---- the number on its own
for (const who of ['seller', 'ana', 'stranger']) {
  for (const step of [1, -1]) {
    await refused(`${who} moving the number by ${step} alone`, () =>
      setDoc(n(as(who)), { count: increment(step) }, { merge: true }));
  }
}
await refused('the seller, naming a meeting that did not move', () => {
  const db = as('seller');
  return writeBatch(db).set(pointer(db), { buyerId: 'ana' })
    .set(n(db), { count: increment(-1) }, { merge: true }).commit();
});
await refused('a guest', () => setDoc(n(guest), { count: 9 }));
await refused('the seller deleting it', () => deleteDoc(n(as('seller'))));
await refused('the seller deleting the meeting', () => deleteDoc(m(as('seller'), 'ana')));
await refused('two meetings called off behind one step', async () => {
  const a = await current('ana'); const b = await current('ben');
  const db = as('seller');
  const off = (d) => ({ at: d.at, proposedBy: d.proposedBy, status: 'cancelled', by: 'seller', updatedAt: serverTimestamp() });
  return writeBatch(db).set(m(db, 'ana'), off(a)).set(m(db, 'ben'), off(b))
    .set(pointer(db), { buyerId: 'ana' })
    .set(n(db), { count: increment(-1) }, { merge: true }).commit();
});

// ---- calling off
await refused('calling off without taking it out', () => move('ana', 'ana', 'cancelled'));
await allowed('the buyer calls off', () => move('ana', 'ana', 'cancelled', { step: -1 }));
await allowed('and it no longer counts', () => countIs(2));
await allowed('the seller calls off one still ahead', () => move('seller', 'ben', 'cancelled', { step: -1 }));
await allowed('one left', () => countIs(1));
await allowed('after calling off, a new time', () => propose('ana', 'ana'));
await allowed('which the other side turns down, with nothing to count', () => move('seller', 'ana', 'cancelled'));
await allowed('still one', () => countIs(1));

// ---- once the time has passed
await setPast('gil');
await refused('the seller cannot call off a past one', () => move('seller', 'gil', 'cancelled', { step: -1 }));
await refused('nor propose over it', () => propose('seller', 'gil'));
await allowed('the buyer says it did not happen', () => move('gil', 'gil', 'cancelled', { step: -1 }));
await allowed('none left', () => countIs(0));
await allowed('a proposal left unanswered', () => propose('dan', 'dan'));
await setPast('dan');
await refused('cannot be agreed to afterwards', () => move('seller', 'dan', 'agreed', { step: 1 }));

// ---- a block
await allowed('agreed, then blocked', async () => {
  await propose('ben', 'ben'); await move('seller', 'ben', 'agreed', { step: 1 });
  await setDoc(doc(as('seller'), 'users/seller/blocked/ben'), {
    chatId: 'live_ben', carTitle: 'x', createdAt: serverTimestamp(),
  });
});
await allowed('the blocked side may still call off', () => move('ben', 'ben', 'cancelled', { step: -1 }));
await refused('but not propose again', () => propose('ben', 'ben'));

// ---- leaving
await admin(async (db) => {
  await setDoc(doc(db, 'users', 'ana'), { name: 'x' });
  await setDoc(doc(db, 'users', 'seller'), { name: 'x' });
});
await allowed('two stand', async () => {
  await propose('ana', 'ana'); await move('seller', 'ana', 'agreed', { step: 1 });
  await propose('gil', 'gil'); await move('seller', 'gil', 'agreed', { step: 1 });
  await countIs(2);
});
const erase = (uid) => {
  const db = as(uid);
  const b = writeBatch(db); b.delete(m(db, uid));
  b.update(n(db), { count: increment(-1) });
  return b.commit();
};
await refused('erasing a meeting while staying', () => erase('ana'));
await allowed('a buyer leaves', async () => {
  await setDoc(doc(as('ana'), 'erasures', 'ana'), { at: serverTimestamp() });
  await deleteDoc(doc(as('ana'), 'users', 'ana'));
});
await refused('the meeting alone, leaving its count behind', () => deleteDoc(m(as('ana'), 'ana')));
await allowed('the meeting and its count', () => erase('ana'));
await allowed('one stays', () => countIs(1));
await allowed('a seller leaves, with the number and every meeting', async () => {
  const db = as('seller');
  await setDoc(doc(db, 'erasures', 'seller'), { at: serverTimestamp() });
  await deleteDoc(doc(db, 'users', 'seller'));
  await deleteDoc(n(db));
  const all = await getDocs(collection(db, 'cars', 'live', 'meetings'));
  if (all.empty) throw new Error('nothing to delete');
  for (const d of all.docs) await deleteDoc(d.ref);
});

await env.cleanup();
const failed = results.filter((r) => !r.ok);
console.log(`\n${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length === 0 ? 0 : 1);
