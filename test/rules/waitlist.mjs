// The early sellers list, executed against the rules.
//
// Written by visitors with no account, so the shape is the only defence.
// The writes here mirror landing/join.js: a REQUEST_TIME createdAt
// (serverTimestamp in the SDK), and the optional fields omitted when empty.
//
// Run: cd test/rules && npm test

import { readFileSync } from 'node:fs';
import {
  initializeTestEnvironment,
  assertSucceeds,
  assertFails,
} from '@firebase/rules-unit-testing';
import {
  doc, setDoc, getDoc, updateDoc, deleteDoc, getDocs, collection,
  serverTimestamp, Timestamp,
} from 'firebase/firestore';

const results = [];
function record(name, ok, detail = '') {
  results.push({ name, ok, detail });
  console.log(`${ok ? 'PASS' : 'FAIL'}  ${name}${detail ? ` — ${detail}` : ''}`);
}
async function allowed(name, run) {
  await seed();
  try { await assertSucceeds(run()); record(name, true); }
  catch (e) { record(name, false, `refused — ${e.message}`); }
}
async function refused(name, run) {
  await seed();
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

async function seed() {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(), 'waitlist', 'old'), {
      name: 'דנה', phone: '0521234567', area: 'מרכז', when: 'now',
      source: 'page', consent: true, createdAt: Timestamp.now(),
    });
  });
}

const visitor = () => env.unauthenticatedContext().firestore();
const operator = () => env.authenticatedContext('op', {
  email: 'davidmalede@gmail.com', email_verified: true,
}).firestore();
const someone = () => env.authenticatedContext('u1').firestore();

const entry = (extra = {}) => ({
  name: 'יוסי', phone: '0501234567', area: 'השרון', when: 'soon',
  source: 'check', consent: true, createdAt: serverTimestamp(), ...extra,
});
const put = (data) => setDoc(doc(visitor(), 'waitlist', 'new1'), data);

await allowed('a visitor with no account joins with the required fields', () =>
  put(entry()));
await allowed('and with every optional field', () =>
  put(entry({ car: 'מאזדה 3', year: 2019, price: 85000 })));

await refused('a plate is refused, however it is named', () =>
  put(entry({ plate: '73950801' })));
await refused('any field not on the list is refused', () =>
  put(entry({ email: 'a@b.c' })));
await refused('without consent', () => put(entry({ consent: false })));
await refused('consent missing altogether', () =>
  put((({ consent, ...d }) => d)(entry())));
await refused('a landline or a short number', () => put(entry({ phone: '031234567' })));
await refused('a number with dashes (the page sends digits only)', () =>
  put(entry({ phone: '050-1234567' })));
await refused('an area not on the list', () => put(entry({ area: 'אילת' })));
await refused('a timing not on the list', () => put(entry({ when: 'never' })));
await refused('a one-letter name', () => put(entry({ name: 'י' })));
await refused('a name past 40', () => put(entry({ name: 'א'.repeat(41) })));
await refused('a car description past 60', () => put(entry({ car: 'א'.repeat(61) })));
await refused('a year as text', () => put(entry({ year: '2019' })));
await refused('a year from before cars', () => put(entry({ year: 1900 })));
await refused('a price of one shekel', () => put(entry({ price: 1 })));
await refused('a date the browser chose', () =>
  put(entry({ createdAt: Timestamp.fromMillis(Date.now() - 86400000) })));

await refused('a visitor cannot read an entry', () =>
  getDoc(doc(visitor(), 'waitlist', 'old')));
await refused('nor can a signed-in user', () =>
  getDoc(doc(someone(), 'waitlist', 'old')));
await refused('nor list them', () => getDocs(collection(someone(), 'waitlist')));
await refused('nobody overwrites an entry', () =>
  setDoc(doc(visitor(), 'waitlist', 'old'), entry()));
await refused('nor edits one', () =>
  updateDoc(doc(operator(), 'waitlist', 'old'), { phone: '0509999999' }));
await refused('a visitor cannot delete one', () =>
  deleteDoc(doc(visitor(), 'waitlist', 'old')));

await allowed('the operator reads the list', () =>
  getDocs(collection(operator(), 'waitlist')));
await allowed('and deletes it after the launch message', () =>
  deleteDoc(doc(operator(), 'waitlist', 'old')));

await env.cleanup();
const failed = results.filter((r) => !r.ok);
console.log(`\n${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length === 0 ? 0 : 1);
