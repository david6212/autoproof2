// Garage receipts a buyer can see (12/2026), executed against the rules.
//
// The owner shows a receipt by storing a redacted copy at `file/shared` and
// switching `receiptShared` on. A signed-in buyer may read that one file,
// only while the car is listed and the switch is on. The original at
// `file/blob` stays the owner's alone.
//
// Run: cd test/rules && npm test

import { readFileSync } from 'node:fs';
import {
  initializeTestEnvironment,
  assertSucceeds,
  assertFails,
} from '@firebase/rules-unit-testing';
import {
  doc, setDoc, getDoc, updateDoc, deleteDoc, writeBatch, Timestamp, Bytes,
} from 'firebase/firestore';

const ME = 'owner-me';
const BUYER = 'buyer-1';
const V = 'v1';
const T = Timestamp.fromMillis(Date.UTC(2026, 2, 14));
const IMG = Bytes.fromUint8Array(new Uint8Array([1, 2, 3]));

const results = [];
function record(name, ok, detail = '') {
  results.push({ name, ok, detail });
  console.log(`${ok ? 'PASS' : 'FAIL'}  ${name}${detail ? ` — ${detail}` : ''}`);
}
async function allowed(name, run, opts) {
  await seed(opts);
  try { await assertSucceeds(run()); record(name, true); }
  catch (e) { record(name, false, `refused — ${e.message}`); }
}
async function refused(name, run, opts) {
  await seed(opts);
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

// listed: is the car on the market. shared: is the switch on.
async function seed({ listed = true, shared = true, hasReceipt = true } = {}) {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    // A live account. Without it the rules read the owner as mid-erasure,
    // which is the one moment a record may be deleted.
    await setDoc(doc(db, 'users', ME), { name: 'דנה' });
    await setDoc(doc(db, 'vehicles', V), {
      ownerId: ME, plate: '12345678', serviceCount: 2, currentKm: 90000,
      isListed: listed, createdAt: T,
    });
    for (const id of ['s1', 's2']) {
      await setDoc(doc(db, `vehicles/${V}/services/${id}`), {
        type: 'routine', title: 'טיפול', date: T, km: 82400, cost: 0,
        hasReceipt: id === 's1' ? hasReceipt : false,
        ...(id === 's1' && shared ? { receiptShared: true } : {}),
        addedByOwnerId: ME, createdAt: T,
      });
    }
    await setDoc(doc(db, `vehicles/${V}/services/s1/file/blob`), { bytes: IMG });
    if (shared) {
      await setDoc(doc(db, `vehicles/${V}/services/s1/file/shared`), { bytes: IMG });
    }
  });
}

const owner = () => env.authenticatedContext(ME).firestore();
const buyer = () => env.authenticatedContext(BUYER).firestore();
const guest = () => env.unauthenticatedContext().firestore();
const shared = (db, s = 's1') => doc(db, `vehicles/${V}/services/${s}/file/shared`);
const original = (db, s = 's1') => doc(db, `vehicles/${V}/services/${s}/file/blob`);
const svc = (db, s = 's1') => doc(db, `vehicles/${V}/services/${s}`);

// ---- what a buyer can open ----
await allowed('a signed-in buyer opens the redacted copy of a shared receipt',
  () => getDoc(shared(buyer())));
await refused('never the original, even while it is shared',
  () => getDoc(original(buyer())));
await refused('not without an account', () => getDoc(shared(guest())));
await refused('not once the car is off the market',
  () => getDoc(shared(buyer())), { listed: false });
await refused('not when the switch is off, even if a copy were left behind',
  async () => {
    await env.withSecurityRulesDisabled((ctx) =>
      setDoc(doc(ctx.firestore(), `vehicles/${V}/services/s1/file/shared`), { bytes: IMG }));
    return getDoc(shared(buyer()));
  }, { shared: false });
await refused('a buyer cannot write a shared copy',
  () => setDoc(shared(buyer(), 's2'), { bytes: IMG }));
await refused('nor switch sharing on',
  () => updateDoc(svc(buyer()), { receiptShared: true }), { shared: false });

// ---- what the owner can do ----
await allowed('the owner shares: copy and switch in one batch, no edit stamp', () => {
  const db = owner();
  const b = writeBatch(db);
  b.set(shared(db), { bytes: IMG, width: 1, height: 1, boxCount: 2 });
  b.update(svc(db), { receiptShared: true });
  return b.commit();
}, { shared: false });
await allowed('and unshares: switch off and copy deleted, no edit stamp', () => {
  const db = owner();
  const b = writeBatch(db);
  b.update(svc(db), { receiptShared: false });
  b.delete(shared(db));
  return b.commit();
});
await refused('there is nothing to share on a record without a receipt',
  () => updateDoc(svc(owner(), 's2'), { receiptShared: true }));
await refused('the switch is a yes or a no',
  () => updateDoc(svc(owner()), { receiptShared: 'yes' }), { shared: false });
await refused('and it cannot ride along with a change to what the record says',
  () => updateDoc(svc(owner()), { receiptShared: true, km: 1000 }), { shared: false });
await allowed('the owner still reads the original',
  () => getDoc(original(owner())));
await refused('a record still cannot be deleted',
  () => deleteDoc(svc(owner())));

await env.cleanup();
const failed = results.filter((r) => !r.ok);
console.log(`\n${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length === 0 ? 0 : 1);
