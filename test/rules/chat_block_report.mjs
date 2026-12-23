// Blocking and reporting in the chat. The block is private to whoever made it
// and enforced here, so it holds against an app that never heard of it.
//
// Run: cd test/rules && npm test

import { readFileSync } from 'node:fs';
import {
  initializeTestEnvironment, assertSucceeds, assertFails,
} from '@firebase/rules-unit-testing';
import {
  doc, setDoc, getDoc, getDocs, updateDoc, deleteDoc, collection, writeBatch,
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
    host: '127.0.0.1',
    port: 8080,
  },
});
await env.clearFirestore();

const as = (uid) => env.authenticatedContext(uid).firestore();
const operator = () => env.authenticatedContext('op', {
  email: 'davidmalede@gmail.com', email_verified: true,
}).firestore();

const chat = (buyerId, sellerId, extra = {}) => ({
  participants: [buyerId, sellerId], buyerId, sellerId, carId: 'car1',
  carTitle: 'מאזדה', carPhoto: '', lastMessage: '', lastMessageAt: null,
  createdAt: Timestamp.now(), lastSenderId: '', lastRead: {}, deliveredAt: {},
  hiddenAt: {}, ...extra,
});
const C = 'car1_buyer';

// Exactly the batch `ChatRepository.sendMessage` commits, in every version.
function send(uid, id = C) {
  const db = as(uid);
  const b = writeBatch(db);
  b.set(doc(collection(db, `chats/${id}/messages`)), {
    senderId: uid, text: 'היי', createdAt: Timestamp.now(),
  });
  b.update(doc(db, 'chats', id), {
    lastMessage: 'היי', lastMessageAt: Timestamp.now(), lastSenderId: uid,
    [`lastRead.${uid}`]: Timestamp.now(),
  });
  return b.commit();
}
const block = (uid, other, extra = {}) =>
  setDoc(doc(as(uid), `users/${uid}/blocked/${other}`), {
    chatId: C, carTitle: 'מאזדה', createdAt: serverTimestamp(), ...extra,
  });

// ---- before any block ----
await allowed('a chat is opened', () => setDoc(doc(as('buyer'), 'chats', C), chat('buyer', 'seller')));
await allowed('buyer writes', () => send('buyer'));
await allowed('seller answers', () => send('seller'));

// ---- a conversation is between the two it names ----
await refused('a third person in a new chat', () =>
  setDoc(doc(as('buyer'), 'chats', 'x1'), { ...chat('buyer', 'seller'), participants: ['buyer', 'seller', 'sock'] }));
await refused('a buyerId that is nobody', () =>
  setDoc(doc(as('buyer'), 'chats', 'x2'), { ...chat('buyer', 'seller'), buyerId: 'ghost' }));
await refused('a chat between two other people', () =>
  setDoc(doc(as('sock'), 'chats', 'x3'), chat('buyer', 'seller')));
await refused('renaming the buyer later', () =>
  updateDoc(doc(as('buyer'), 'chats', C), { buyerId: 'ghost' }));

// ---- who may write and see a block ----
await refused('blocking on somebody else\'s behalf', () =>
  setDoc(doc(as('buyer'), 'users/seller/blocked/sock'), { chatId: C, carTitle: '', createdAt: serverTimestamp() }));
await refused('blocking yourself', () => block('seller', 'seller'));
await refused('a block carrying anything else', () => block('seller', 'buyer', { name: 'x' }));
await allowed('the seller blocks the buyer', () => block('seller', 'buyer'));
await allowed('and sees their own list', () => getDocs(collection(as('seller'), 'users/seller/blocked')));
await refused('the blocked person cannot see it', () => getDoc(doc(as('buyer'), 'users/seller/blocked/buyer')));
await refused('nor lift it', () => deleteDoc(doc(as('buyer'), 'users/seller/blocked/buyer')));

// ---- what a block stops ----
await refused('the blocked person writes', () => send('buyer'));
await refused('a message without the summary', () =>
  setDoc(doc(as('buyer'), `chats/${C}/messages/m1`), { senderId: 'buyer', text: 'היי', createdAt: Timestamp.now() }));
await refused('words slipped into the summary instead', () =>
  updateDoc(doc(as('buyer'), 'chats', C), { lastMessage: 'ובכל זאת' }));
await refused('the one who blocked does not write either', () => send('seller'));
await refused('a new chat about another car', () =>
  setDoc(doc(as('buyer'), 'chats', 'car2_buyer'), chat('buyer', 'seller')));
await refused('the same with the roles reversed', () =>
  setDoc(doc(as('buyer'), 'chats', 'car3_seller'), chat('seller', 'buyer')));

// ---- and what it leaves alone ----
await allowed('old messages stay readable', () => getDocs(collection(as('buyer'), `chats/${C}/messages`)));
await allowed('a read mark', () => updateDoc(doc(as('buyer'), 'chats', C), { 'lastRead.buyer': Timestamp.now() }));
await allowed('hiding the chat', () => updateDoc(doc(as('seller'), 'chats', C), { 'hiddenAt.seller': Timestamp.now() }));
await allowed('the blocked person talks to somebody else', () =>
  setDoc(doc(as('buyer'), 'chats', 'car9_buyer'), chat('buyer', 'other')));

// ---- reports ----
const R = (uid, other) => `${C}__${other}__${uid}`;
const report = (uid, other, extra = {}, id = R(uid, other)) =>
  setDoc(doc(as(uid), 'chat_reports', id), {
    chatId: C, reportedUid: other, reporterUid: uid, note: 'הטרדה',
    createdAt: serverTimestamp(), handledAt: null, ...extra,
  });
await allowed('a report that does not exist yet may be looked up', () =>
  getDoc(doc(as('seller'), 'chat_reports', R('seller', 'buyer'))));
await allowed('a blocked chat can still be reported', () => report('seller', 'buyer'));
await refused('twice while it waits', () => report('seller', 'buyer'));
await refused('somebody who is not in the chat', () => report('seller', 'other'));
await refused('by somebody who is not in the chat', () => report('sock', 'buyer'));
await refused('yourself', () => report('buyer', 'buyer'));
await refused('a chat that does not exist', () =>
  report('buyer', 'seller', { chatId: 'nope' }, 'nope__seller__buyer'));
await refused('under another id', () => report('buyer', 'seller', {}, `extra__seller__buyer`));
await refused('with the messages attached', () => report('buyer', 'seller', { messages: ['x'] }));
await refused('an endless note', () => report('buyer', 'seller', { note: 'א'.repeat(1001) }));
await refused('the reported person reads it', () => getDoc(doc(as('buyer'), 'chat_reports', R('seller', 'buyer'))));
await allowed('the operator reads the inbox', () => getDocs(collection(operator(), 'chat_reports')));
await refused('nobody else does', () => getDocs(collection(as('seller'), 'chat_reports')));
await refused('the operator does not get the messages', () => getDocs(collection(operator(), `chats/${C}/messages`)));
await refused('the operator edits the words', () =>
  updateDoc(doc(operator(), 'chat_reports', R('seller', 'buyer')), { note: 'x' }));
await allowed('the operator marks it handled', () =>
  updateDoc(doc(operator(), 'chat_reports', R('seller', 'buyer')), { handledAt: serverTimestamp() }));
await allowed('and it may be filed again', () => report('seller', 'buyer'));
await refused('no report is deleted', () => deleteDoc(doc(as('seller'), 'chat_reports', R('seller', 'buyer'))));

// ---- undone ----
await allowed('the seller unblocks', () => deleteDoc(doc(as('seller'), 'users/seller/blocked/buyer')));
await allowed('buyer writes again', () => send('buyer'));
await allowed('seller writes again', () => send('seller'));

await env.cleanup();
const failed = results.filter((r) => !r.ok);
console.log(`\n${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length === 0 ? 0 : 1);
