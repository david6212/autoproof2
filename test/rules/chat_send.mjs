// Sending a message: the message and the chat's summary go in ONE batch
// (`ChatRepository.sendMessage`), so the rules must admit both together.
//
// Run: cd test/rules && npm test

import { readFileSync } from 'node:fs';
import {
  initializeTestEnvironment,
  assertSucceeds,
  assertFails,
} from '@firebase/rules-unit-testing';
import { doc, setDoc, collection, writeBatch, Timestamp } from 'firebase/firestore';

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
await env.withSecurityRulesDisabled((ctx) =>
  setDoc(doc(ctx.firestore(), 'chats', 'c1'), {
    participants: ['buyer', 'seller'], buyerId: 'buyer', sellerId: 'seller',
    carId: 'car1', lastMessage: '', createdAt: Timestamp.now(),
  }));
function send(uid, text) {
  const db = env.authenticatedContext(uid).firestore();
  const b = writeBatch(db);
  b.set(doc(collection(db, 'chats/c1/messages')), {
    senderId: uid, text, createdAt: Timestamp.now(),
  });
  b.update(doc(db, 'chats', 'c1'), {
    lastMessage: text, lastMessageAt: Timestamp.now(), lastSenderId: uid,
    [`lastRead.${uid}`]: Timestamp.now(),
  });
  return b.commit();
}
await allowed('a buyer sends', () => send('buyer', 'היי'));
await allowed('the seller answers', () => send('seller', 'שלום'));
await allowed('2,000 characters, the most the field accepts', () => send('buyer', 'א'.repeat(2000)));
await refused('one more', () => send('buyer', 'א'.repeat(2001)));
await refused('somebody outside the conversation', () => send('stranger', 'היי'));

await env.cleanup();
const failed = results.filter((r) => !r.ok);
console.log(`\n${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length === 0 ? 0 : 1);
