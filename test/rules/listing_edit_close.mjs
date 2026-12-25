// The seller edits their own words on a listing, and closing it releases the
// passport in the same batch. Shapes match CarRepository.updateDetails and
// CarRepository.closeMyListing.
//
// Also the odometer evidence (SEC-01): `plateHistorySnapshot` is what the
// buyer's rollback banner reads, the seller's own document is where it lives,
// and until 25/12/2026 no rule mentioned it at all — so an honest publish
// could be followed by one `PATCH` that emptied it and the banner was gone.
// Remove the `plateHistorySnapshot` clause from the cars update rule and the
// three `assertFails` cases below go green the wrong way.
//
// Run: cd test/rules && npm test

import { readFileSync } from 'node:fs';
import { initializeTestEnvironment, assertSucceeds, assertFails } from '@firebase/rules-unit-testing';
import {
  doc, setDoc, updateDoc, getDocs, collection, query, where, writeBatch, Timestamp,
} from 'firebase/firestore';

let failed = 0;
async function check(name, assertion, run) {
  try { await assertion(run()); console.log(`PASS  ${name}`); }
  catch (e) { failed++; console.log(`FAIL  ${name} — ${e.message}`); }
}

const env = await initializeTestEnvironment({
  projectId: 'bonnetcheck-rules-test',
  firestore: { rules: readFileSync('../../firestore.rules', 'utf8'), host: '127.0.0.1', port: 8080 },
});
await env.clearFirestore();
await env.withSecurityRulesDisabled(async (ctx) => {
  const db = ctx.firestore();
  await setDoc(doc(db, 'cars', 'c1'), {
    sellerId: 'seller', status: 'active', price: 98000, km: 92000,
    createdAt: Timestamp.now(), serviceCount: 2, hasDocumentedHistory: false,
    // This plate's earlier listings, copied on at publish time. It is the only
    // thing a buyer's rollback check reads (SEC-01).
    plateHistorySnapshot: [
      { carId: 'older', km: 180000, price: 70000, sellerType: 'private' },
    ],
  });
  await setDoc(doc(db, 'vehicles', 'v1'), {
    ownerId: 'seller', serviceCount: 2, isListed: true, activeCarId: 'c1',
  });
});

const seller = env.authenticatedContext('seller').firestore();
const other = env.authenticatedContext('other').firestore();
const edit = { price: 95000, km: 93000, area: 'חיפה', hand: 2, handStated: true, description: 'x', reasonForSelling: 'y' };
const close = (db) => {
  const b = writeBatch(db);
  b.update(doc(db, 'cars', 'c1'), { status: 'sold' });
  b.update(doc(db, 'vehicles', 'v1'), { isListed: false, activeCarId: null });
  return b.commit();
};

await check('the seller edits price and details', assertSucceeds, () => updateDoc(doc(seller, 'cars', 'c1'), edit));
await check('nobody else can', assertFails, () => updateDoc(doc(other, 'cars', 'c1'), { price: 1 }));
await check('the odometer evidence cannot be emptied', assertFails,
  () => updateDoc(doc(seller, 'cars', 'c1'), { plateHistorySnapshot: [] }));
await check('nor rewritten to a kinder number', assertFails,
  () => updateDoc(doc(seller, 'cars', 'c1'), {
    plateHistorySnapshot: [{ carId: 'older', km: 60000, price: 70000, sellerType: 'private' }],
  }));
await check('nor smuggled out beside an honest price edit', assertFails,
  () => updateDoc(doc(seller, 'cars', 'c1'), { price: 94000, plateHistorySnapshot: [] }));
await check('and an edit that leaves it alone still goes through', assertSucceeds,
  () => updateDoc(doc(seller, 'cars', 'c1'), { price: 94000 }));

await check('the seller finds their passports', assertSucceeds,
  () => getDocs(query(collection(seller, 'vehicles'), where('ownerId', '==', 'seller'))));
await check('nobody else can close it', assertFails, () => close(other));
await check('closing releases the passport in one batch', assertSucceeds, () => close(seller));

await env.cleanup();
process.exit(failed ? 1 : 0);
