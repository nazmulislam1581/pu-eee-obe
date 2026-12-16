// Firestore security-rules tests. Run: npm install && npm run test:rules
import { readFileSync } from 'node:fs';
import { after, before, beforeEach, describe, it } from 'node:test';
import { assertFails, assertSucceeds, initializeTestEnvironment } from '@firebase/rules-unit-testing';
import { collection, deleteDoc, doc, getDoc, getDocs, query, setDoc, updateDoc, where } from 'firebase/firestore';

let env;
const ADMIN = 'admin@pu.edu';
const T1 = 'teacher1@pu.edu';
const T2 = 'teacher2@pu.edu';
const INACTIVE = 'old@pu.edu';

const as = (email, verified = true) =>
  env.authenticatedContext(email.replace(/\W/g, '_'), { email, email_verified: verified }).firestore();

const offering = (teacher, status = 'draft') => ({
  semesterId: 's1', semesterName: 'Spring 2027', courseId: 'EEE3109', code: 'EEE 3109', title: 'Measurement',
  credit: 3, type: 'theory', levelTerm: 'L3-T1', category: 'EEE Core', section: 'A',
  teacherEmail: teacher, teacherName: 'T', status, cos: ['a', 'b'], mapping: { 1: [3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0] },
  students: [], assessments: [], results: null,
});

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-obe',
    firestore: { rules: readFileSync('firestore.rules', 'utf8') },
  });
});

after(async () => { await env.cleanup(); });

beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, 'staff', ADMIN), { name: 'Admin', role: 'admin', active: true });
    await setDoc(doc(db, 'staff', T1), { name: 'Teacher 1', role: 'teacher', active: true });
    await setDoc(doc(db, 'staff', T2), { name: 'Teacher 2', role: 'teacher', active: true });
    await setDoc(doc(db, 'staff', INACTIVE), { name: 'Old', role: 'admin', active: false });
    await setDoc(doc(db, 'settings', 'global'), { threshold: 60 });
    await setDoc(doc(db, 'courses', 'EEE3109'), { code: 'EEE 3109' });
    await setDoc(doc(db, 'batches', '62'), { name: '62', students: [{ id: '1', name: 'A' }] });
    await setDoc(doc(db, 'offerings', 'o1'), offering(T1));
    await setDoc(doc(db, 'offerings', 'o2'), offering(T2));
    await setDoc(doc(db, 'offerings', 'o3'), offering(T1, 'submitted'));
  });
});

describe('who can get in', () => {
  it('signed-out users read nothing', async () => {
    await assertFails(getDoc(doc(env.unauthenticatedContext().firestore(), 'courses', 'EEE3109')));
  });
  it('an unverified email is refused', async () => {
    await assertFails(getDoc(doc(as(T1, false), 'courses', 'EEE3109')));
  });
  it('a verified email that is not on the staff list is refused', async () => {
    await assertFails(getDoc(doc(as('stranger@gmail.com'), 'courses', 'EEE3109')));
    await assertFails(getDoc(doc(as('stranger@gmail.com'), 'settings', 'global')));
  });
  it('an inactive staff member is refused', async () => {
    await assertFails(getDoc(doc(as(INACTIVE), 'courses', 'EEE3109')));
  });
  it('anyone signed in can read only their own staff entry', async () => {
    await assertSucceeds(getDoc(doc(as(T1), 'staff', T1)));
    await assertSucceeds(getDoc(doc(as('stranger@gmail.com'), 'staff', 'stranger@gmail.com')));
    await assertFails(getDoc(doc(as(T1), 'staff', T2)));
  });
  it('email case does not matter', async () => {
    await assertSucceeds(getDoc(doc(as('Teacher1@PU.edu'), 'courses', 'EEE3109')));
  });
});

describe('teacher', () => {
  it('reads courses and settings but cannot change them', async () => {
    const db = as(T1);
    await assertSucceeds(getDoc(doc(db, 'courses', 'EEE3109')));
    await assertSucceeds(getDoc(doc(db, 'settings', 'global')));
    await assertFails(setDoc(doc(db, 'courses', 'EEE3109'), { code: 'X' }));
    await assertFails(setDoc(doc(db, 'settings', 'global'), { threshold: 10 }));
  });
  it('cannot make themselves admin or add staff', async () => {
    const db = as(T1);
    await assertFails(updateDoc(doc(db, 'staff', T1), { role: 'admin' }));
    await assertFails(setDoc(doc(db, 'staff', 'friend@pu.edu'), { role: 'teacher', active: true }));
  });
  it('reads only their own offerings (and the list query works)', async () => {
    const db = as(T1);
    await assertSucceeds(getDoc(doc(db, 'offerings', 'o1')));
    await assertFails(getDoc(doc(db, 'offerings', 'o2')));
    await assertSucceeds(getDocs(query(collection(db, 'offerings'), where('teacherEmail', '==', T1))));
    await assertFails(getDocs(collection(db, 'offerings')));
  });
  it('can save students, marks and results on their own draft', async () => {
    await assertSucceeds(updateDoc(doc(as(T1), 'offerings', 'o1'), {
      students: [{ id: '1', name: 'A' }], assessments: [{ key: 'CT', marks: { 1: [5] } }], results: { avgCo: 2 },
      updatedBy: T1,
    }));
  });
  it('can submit their own draft', async () => {
    await assertSucceeds(updateDoc(doc(as(T1), 'offerings', 'o1'), { status: 'submitted' }));
  });
  it('cannot approve, reassign, or change the CO mapping', async () => {
    const db = as(T1);
    await assertFails(updateDoc(doc(db, 'offerings', 'o1'), { status: 'approved' }));
    await assertFails(updateDoc(doc(db, 'offerings', 'o1'), { teacherEmail: T2 }));
    await assertFails(updateDoc(doc(db, 'offerings', 'o1'), { mapping: { 1: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0] } }));
    await assertFails(updateDoc(doc(db, 'offerings', 'o1'), { credit: 9 }));
  });
  it('cannot change an offering after submitting it', async () => {
    await assertFails(updateDoc(doc(as(T1), 'offerings', 'o3'), { students: [] }));
    await assertFails(updateDoc(doc(as(T1), 'offerings', 'o3'), { status: 'draft' }));
  });
  it("cannot touch another teacher's offering", async () => {
    await assertFails(updateDoc(doc(as(T1), 'offerings', 'o2'), { students: [] }));
  });
  it('cannot create or delete offerings', async () => {
    const db = as(T1);
    await assertFails(setDoc(doc(db, 'offerings', 'new'), offering(T1)));
    await assertFails(deleteDoc(doc(db, 'offerings', 'o1')));
  });
});

describe('admin', () => {
  it('can read and write everything', async () => {
    const db = as(ADMIN);
    await assertSucceeds(getDocs(collection(db, 'offerings')));
    await assertSucceeds(getDocs(collection(db, 'staff')));
    await assertSucceeds(setDoc(doc(db, 'settings', 'global'), { threshold: 55 }));
    await assertSucceeds(setDoc(doc(db, 'courses', 'NEW1'), { code: 'NEW 1' }));
    await assertSucceeds(setDoc(doc(db, 'staff', 'new@pu.edu'), { name: 'N', role: 'teacher', active: true }));
    await assertSucceeds(setDoc(doc(db, 'offerings', 'o9'), offering(T2)));
    await assertSucceeds(updateDoc(doc(db, 'offerings', 'o3'), { status: 'approved' }));
    await assertSucceeds(updateDoc(doc(db, 'offerings', 'o3'), { status: 'draft' }));
    await assertSucceeds(deleteDoc(doc(db, 'offerings', 'o2')));
  });
  it('an unverified admin is refused', async () => {
    await assertFails(getDoc(doc(as(ADMIN, false), 'settings', 'global')));
  });
});

describe('batch student lists', () => {
  it('every active staff member can read them', async () => {
    await assertSucceeds(getDoc(doc(as(T1), 'batches', '62')));
    await assertSucceeds(getDocs(collection(as(T2), 'batches')));
    await assertSucceeds(getDoc(doc(as(ADMIN), 'batches', '62')));
  });
  it('outsiders, unverified and inactive users cannot read them', async () => {
    await assertFails(getDoc(doc(env.unauthenticatedContext().firestore(), 'batches', '62')));
    await assertFails(getDoc(doc(as(T1, false), 'batches', '62')));
    await assertFails(getDoc(doc(as('stranger@gmail.com'), 'batches', '62')));
    await assertFails(getDoc(doc(as(INACTIVE), 'batches', '62')));
  });
  it('only an admin can create, change or delete a batch', async () => {
    const list = { name: '63', students: [{ id: '9', name: 'Z' }] };
    await assertSucceeds(setDoc(doc(as(ADMIN), 'batches', '63'), list));
    await assertSucceeds(updateDoc(doc(as(ADMIN), 'batches', '63'), { students: [] }));
    await assertSucceeds(deleteDoc(doc(as(ADMIN), 'batches', '63')));
    await assertFails(setDoc(doc(as(T1), 'batches', '64'), list));
    await assertFails(updateDoc(doc(as(T1), 'batches', '62'), { students: [] }));
    await assertFails(deleteDoc(doc(as(T1), 'batches', '62')));
  });
});
