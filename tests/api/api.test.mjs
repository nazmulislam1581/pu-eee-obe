// API tests (replace the old Firestore rules tests): run against `php -S` with a fresh test database,
// see tests/api/setup.php.  BASE defaults to http://127.0.0.1:8099/api/index.php
import test from 'node:test';
import assert from 'node:assert/strict';

const BASE = process.env.API_BASE || 'http://127.0.0.1:8099/api/index.php';
const ADMIN = { email: 'admin@pu.edu', password: 'AdminPass!2027' };
const PW = 'Teacher!2027pw';

async function call(action, { body, token, query = {}, headers = {} } = {}) {
  const url = new URL(BASE);
  url.searchParams.set('action', action);
  for (const [k, v] of Object.entries(query)) url.searchParams.set(k, v);
  const r = await fetch(url, {
    method: body === undefined ? 'GET' : 'POST',
    headers: { ...(body === undefined ? {} : { 'content-type': 'application/json' }), ...(token ? { 'x-auth-token': token } : {}), ...headers },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  let json = {};
  try { json = await r.json(); } catch { /* 304 */ }
  return { status: r.status, json, etag: r.headers.get('etag') };
}
const login = async (email, password) => (await call('login', { body: { email, password } }));
const put = (token, coll, id, data, extra = {}) => call('put', { token, body: { coll, id, data, ...extra } });
const update = (token, coll, id, data) => call('update', { token, body: { coll, id, data } });
const remove = (token, coll, id) => call('delete', { token, body: { coll, id } });
const list = (token, coll, query = {}) => call('list', { token, query: { coll, ...query } });

let admin, t1, t2, stranger;

test('setup: admin signs in, adds staff, teachers register and verify', async () => {
  const a = await login(ADMIN.email, ADMIN.password);
  assert.equal(a.status, 200);
  admin = a.json.token;
  assert.equal((await put(admin, 'staff', 'teacher1@pu.edu', { name: 'T One', role: 'teacher', active: true })).status, 200);
  assert.equal((await put(admin, 'staff', 'teacher2@pu.edu', { name: 'T Two', role: 'teacher', active: true })).status, 200);
  assert.equal((await put(admin, 'staff', 'off@pu.edu', { name: 'Inactive', role: 'teacher', active: false })).status, 200);

  // not on the staff list -> cannot register
  const no = await call('register', { body: { name: 'X', email: 'stranger@gmail.com', password: PW } });
  assert.equal(no.status, 403);
  // inactive staff cannot register either
  assert.equal((await call('register', { body: { name: 'X', email: 'off@pu.edu', password: PW } })).status, 403);
  // weak password
  assert.equal((await call('register', { body: { name: 'T', email: 'teacher1@pu.edu', password: 'short' } })).status, 400);

  for (const [email, name] of [['teacher1@pu.edu', 'T One'], ['teacher2@pu.edu', 'T Two']]) {
    const r = await call('register', { body: { name, email, password: PW } });
    assert.equal(r.status, 200, JSON.stringify(r.json));
    assert.equal(r.json.needsVerify, true);
    // cannot sign in before verifying
    const early = await login(email, PW);
    assert.equal(early.status, 403);
    assert.equal(early.json.needsVerify, true);
    // duplicate registration
    assert.equal((await call('register', { body: { name, email, password: PW } })).status, 409);
    const res = await call('resend_verify', { body: { email } });
    assert.ok(res.json.verifyToken);
    const v = await fetch(`${BASE}?action=verify&t=${res.json.verifyToken}`);
    assert.equal(v.status, 200);
    assert.match(await v.text(), /Email verified/);
  }
  t1 = (await login('teacher1@pu.edu', PW)).json.token;
  t2 = (await login('teacher2@pu.edu', PW)).json.token;
  assert.ok(t1 && t2);
  assert.equal((await login('teacher1@pu.edu', 'wrong-password')).status, 401);
});

test('a verified user who is not on the staff list is blocked from all data', async () => {
  // admin makes an entry, the person registers, then the admin deactivates the entry
  await put(admin, 'staff', 'late@pu.edu', { name: 'Late', role: 'teacher', active: true });
  const r = await call('register', { body: { name: 'Late', email: 'late@pu.edu', password: PW } });
  await call('user_verify', { token: admin, body: { email: 'late@pu.edu' } });
  stranger = (await login('late@pu.edu', PW)).json.token;
  assert.ok(stranger);
  assert.equal((await call('me', { token: stranger })).json.staff.role, 'teacher');
  await put(admin, 'staff', 'late@pu.edu', { name: 'Late', role: 'teacher', active: false });
  assert.equal((await call('me', { token: stranger })).json.staff, null);
  assert.equal((await list(stranger, 'courses')).status, 403);
  assert.equal((await list(stranger, 'offerings')).status, 403);
  assert.equal((await put(stranger, 'courses', 'x', { code: 'X' })).status, 403);
});

test('no token or a bad token is refused', async () => {
  assert.equal((await list(undefined, 'courses')).status, 401);
  assert.equal((await list('0'.repeat(64), 'courses')).status, 401);
  assert.equal((await call('me')).status, 401);
});

test('admin-only collections: staff can read, only admin can write', async () => {
  assert.equal((await put(admin, 'courses', 'EEE3109', { code: 'EEE 3109', title: 'Measurement' })).status, 200);
  assert.equal((await put(admin, 'semesters', 's1', { name: 'Spring 2027' })).status, 200);
  assert.equal((await put(admin, 'settings', 'global', { threshold: 60, poTarget: 2 })).status, 200);
  assert.equal((await put(admin, 'batches', '62', { name: '62', students: [{ id: '1', name: 'A' }] }, { create: true })).status, 200);
  // creating the same batch again fails
  assert.equal((await put(admin, 'batches', '62', { name: '62', students: [] }, { create: true })).status, 409);
  for (const coll of ['courses', 'semesters', 'settings', 'batches']) {
    const r = await list(t1, coll);
    assert.equal(r.status, 200, coll);
    assert.ok(r.json.docs.length >= 1, coll);
    assert.equal((await put(t1, coll, 'hack', { x: 1 })).status, 403, coll);
    assert.equal((await remove(t1, coll, r.json.docs[0].id)).status, 403, coll);
  }
  assert.equal((await put(t1, 'batches', '62', { name: '62', students: [] })).status, 403);
  assert.equal((await update(t1, 'batches', '62', { students: [] })).status, 403);
  assert.equal((await update(admin, 'batches', '62', { students: [{ id: '1', name: 'A' }, { id: '2', name: 'B' }] })).status, 200);
  const b = await call('get', { token: t2, query: { coll: 'batches', id: '62' } });
  assert.equal(b.json.doc.data.students.length, 2);
});

test('staff list: a teacher sees only their own entry and cannot change it', async () => {
  const mine = await list(t1, 'staff');
  assert.deepEqual(mine.json.docs.map((d) => d.id), ['teacher1@pu.edu']);
  assert.equal((await put(t1, 'staff', 'teacher1@pu.edu', { role: 'admin' })).status, 403);
  assert.equal((await update(t1, 'staff', 'teacher1@pu.edu', { role: 'admin' })).status, 403);
  assert.equal((await call('get', { token: t1, query: { coll: 'staff', id: 'teacher2@pu.edu' } })).status, 403);
  assert.ok((await list(admin, 'staff')).json.docs.length >= 4);
  assert.equal((await call('users', { token: t1 })).status, 403);
  assert.ok((await call('users', { token: admin })).json.users.length >= 3);
});

test('offerings: a teacher reads only their own and changes only the work fields while draft', async () => {
  const base = { semesterId: 's1', code: 'EEE 3109', title: 'Measurement', status: 'draft', students: [], assessments: [] };
  assert.equal((await put(admin, 'offerings', 'o1', { ...base, teacherEmail: 'teacher1@pu.edu' })).status, 200);
  assert.equal((await put(admin, 'offerings', 'o2', { ...base, code: 'EEE 3110', teacherEmail: 'teacher2@pu.edu' })).status, 200);

  assert.deepEqual((await list(t1, 'offerings')).json.docs.map((d) => d.id), ['o1']);
  assert.deepEqual((await list(t2, 'offerings')).json.docs.map((d) => d.id), ['o2']);
  assert.equal((await list(admin, 'offerings')).json.docs.length, 2);
  assert.equal((await list(admin, 'offerings', { semesterId: 's1', teacher: 'teacher2@pu.edu' })).json.docs.length, 1);
  assert.equal((await call('get', { token: t1, query: { coll: 'offerings', id: 'o2' } })).status, 403);

  // teacher cannot create, delete, reassign or touch fields outside the work fields
  assert.equal((await put(t1, 'offerings', 'o3', { ...base, teacherEmail: 'teacher1@pu.edu' })).status, 403);
  assert.equal((await remove(t1, 'offerings', 'o1')).status, 403);
  assert.equal((await update(t1, 'offerings', 'o1', { teacherEmail: 'teacher2@pu.edu' })).status, 403);
  assert.equal((await update(t1, 'offerings', 'o1', { title: 'Hacked' })).status, 403);
  assert.equal((await update(t1, 'offerings', 'o1', { status: 'approved' })).status, 403);
  assert.equal((await update(t1, 'offerings', 'o2', { students: [] })).status, 403);

  // the allowed work: students, assessments, results, submit
  const ok = await update(t1, 'offerings', 'o1', { students: [{ id: '1', name: 'A' }], results: { avgCo: 2 }, updatedBy: 'someone-else' });
  assert.equal(ok.status, 200);
  let o = (await call('get', { token: t1, query: { coll: 'offerings', id: 'o1' } })).json.doc.data;
  assert.equal(o.students.length, 1);
  assert.equal(o.title, 'Measurement');
  assert.equal(o.updatedBy, 'teacher1@pu.edu'); // set by the server, not by the client
  assert.equal((await update(t1, 'offerings', 'o1', { status: 'submitted' })).status, 200);
  o = (await call('get', { token: t1, query: { coll: 'offerings', id: 'o1' } })).json.doc.data;
  assert.equal(o.status, 'submitted');
  assert.ok(o.submittedAt);
  // after submitting the teacher can no longer change it
  assert.equal((await update(t1, 'offerings', 'o1', { students: [] })).status, 403);
  // admin can approve / reopen / reassign
  assert.equal((await update(admin, 'offerings', 'o1', { status: 'draft' })).status, 200);
  assert.equal((await update(t1, 'offerings', 'o1', { students: [] })).status, 200);
});

test('batch_put imports many courses and can skip existing ones', async () => {
  const docs = [{ id: 'A1', data: { code: 'A 1' } }, { id: 'EEE3109', data: { code: 'CHANGED' } }];
  const r = await call('batch_put', { token: admin, body: { coll: 'courses', docs, skipExisting: true } });
  assert.equal(r.json.count, 1);
  assert.equal((await call('get', { token: admin, query: { coll: 'courses', id: 'EEE3109' } })).json.doc.data.code, 'EEE 3109');
  assert.equal((await call('batch_put', { token: t1, body: { coll: 'courses', docs } })).status, 403);
});

test('ETag: an unchanged list answers 304', async () => {
  const first = await call('list', { token: admin, query: { coll: 'courses' } });
  assert.ok(first.etag);
  const again = await call('list', { token: admin, query: { coll: 'courses' }, headers: { 'if-none-match': first.etag } });
  assert.equal(again.status, 304);
  await put(admin, 'courses', 'A1', { code: 'A 1 v2' });
  const changed = await call('list', { token: admin, query: { coll: 'courses' }, headers: { 'if-none-match': first.etag } });
  assert.equal(changed.status, 200);
});

test('bad input is refused', async () => {
  assert.equal((await list(admin, 'nope')).status, 400);
  assert.equal((await put(admin, 'courses', '../x', { a: 1 })).status, 400);
  assert.equal((await update(admin, 'courses', 'does-not-exist', { a: 1 })).status, 404);
  assert.equal((await put(admin, 'courses', 'x', 'not-an-object')).status, 400);
});

test('password reset sets a new password and signs the old sessions out', async () => {
  const r = await call('reset_request', { body: { email: 'teacher2@pu.edu' } });
  assert.ok(r.json.resetToken);
  const form = await fetch(`${BASE}?action=reset_form`, {
    method: 'POST', headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({ t: r.json.resetToken, p1: 'NewPass!2028x', p2: 'NewPass!2028x' }),
  });
  assert.match(await form.text(), /Password changed/);
  assert.equal((await call('me', { token: t2 })).status, 401);
  assert.equal((await login('teacher2@pu.edu', PW)).status, 401);
  assert.equal((await login('teacher2@pu.edu', 'NewPass!2028x')).status, 200);
  // asking for a reset of an unknown email does not reveal anything
  const unknown = await call('reset_request', { body: { email: 'nobody@pu.edu' } });
  assert.equal(unknown.status, 200);
  assert.equal(unknown.json.resetToken, undefined);
});

test('sign out ends the session', async () => {
  const s = (await login(ADMIN.email, ADMIN.password)).json.token;
  assert.equal((await call('me', { token: s })).status, 200);
  assert.equal((await call('logout', { token: s, body: {} })).status, 200);
  assert.equal((await call('me', { token: s })).status, 401);
});
