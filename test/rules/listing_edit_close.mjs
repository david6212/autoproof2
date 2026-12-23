// The seller edits their own words on a listing, and closing it releases the
// passport in the same batch. Shapes match CarRepository.updateDetails and
// CarRepository.closeMyListing.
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
await check('the seller finds their passports', assertSucceeds,
  () => getDocs(query(collection(seller, 'vehicles'), where('ownerId', '==', 'seller'))));
await check('nobody else can close it', assertFails, () => close(other));
await check('closing releases the passport in one batch', assertSucceeds, () => close(seller));

await env.cleanup();
process.exit(failed ? 1 : 0);
