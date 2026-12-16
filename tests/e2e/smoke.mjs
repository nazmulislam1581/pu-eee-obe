// Browser smoke test: seeds the Firebase emulators with sample data, opens the built
// web app as admin and as teacher, and saves screenshots + console output for review.
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { initializeTestEnvironment } from '@firebase/rules-unit-testing';
import { doc, setDoc } from 'firebase/firestore';
import { chromium } from 'playwright';

const OUT = 'ci-logs/e2e';
mkdirSync(OUT, { recursive: true });
const AUTH = 'http://127.0.0.1:9099';
const APP = 'http://localhost:5000/?emulator=1';
const PW = 'Passw0rd!2027';
const logs = [];

async function createUser(email) {
  const r = await fetch(`${AUTH}/identitytoolkit.googleapis.com/v1/accounts:signUp?key=demo-key`, {
    method: 'POST', headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ email, password: PW, returnSecureToken: true }),
  });
  const j = await r.json();
  const u = await fetch(`${AUTH}/identitytoolkit.googleapis.com/v1/projects/demo-obe/accounts:update`, {
    method: 'POST', headers: { 'content-type': 'application/json', authorization: 'Bearer owner' },
    body: JSON.stringify({ localId: j.localId, emailVerified: true }),
  });
  logs.push(`user ${email}: ${r.status}/${u.status}`);
}

// ---------- seed data
const curriculum = JSON.parse(readFileSync('assets/curriculum.json', 'utf8'));
const fixtures = JSON.parse(readFileSync('test/fixtures/workbooks.json', 'utf8'));
const byCode = Object.fromEntries(curriculum.map((c) => [c.code, c]));
const idOf = (code) => code.replace(/[^A-Za-z0-9]/g, '').toUpperCase();
const mappingDoc = (rows) => Object.fromEntries(rows.map((r, k) => [String(k + 1), r]));

const env = await initializeTestEnvironment({ projectId: 'demo-obe', firestore: { rules: readFileSync('firestore.rules', 'utf8') } });
await env.withSecurityRulesDisabled(async (ctx) => {
  const db = ctx.firestore();
  await setDoc(doc(db, 'staff', 'admin@pu.edu'), { email: 'admin@pu.edu', name: 'OBE Admin', role: 'admin', active: true });
  await setDoc(doc(db, 'staff', 'teacher1@pu.edu'), { email: 'teacher1@pu.edu', name: 'Md. Sample Teacher', role: 'teacher', active: true });
  await setDoc(doc(db, 'staff', 'teacher2@pu.edu'), { email: 'teacher2@pu.edu', name: 'Second Teacher', role: 'teacher', active: true });
  await setDoc(doc(db, 'semesters', 's1'), { name: 'Spring 2027', createdAt: new Date() });
  await setDoc(doc(db, 'settings', 'global'), {
    institution: 'Prime University', department: 'Department of Electrical and Electronic Engineering', threshold: 60,
    benchmarks: [{ pct: 50, level: 1, remark: 'Low' }, { pct: 60, level: 2, remark: 'Medium' }, { pct: 80, level: 3, remark: 'High' }],
    poTarget: 2, activeSemesterId: 's1',
  });
  for (const c of curriculum) {
    const mapping = c.cos.map(() => Array(12).fill(0));
    for (const [k, pos] of Object.entries(c.map)) for (const p of pos) mapping[Number(k) - 1][p - 1] = 3;
    await setDoc(doc(db, 'courses', idOf(c.code)), {
      code: c.code, title: c.title, credit: c.credit, type: c.type, levelTerm: c.lt, category: c.category,
      cos: c.cos, mapping: mappingDoc(mapping), note: c.note || '',
    });
  }
  let i = 0;
  for (const f of fixtures) {
    const c = byCode[f.code];
    const mine = ['EEE 3109', 'EEE 3110'].includes(f.code);
    if (!mine && i++ % 3 !== 0) continue; // a third of the other courses, to fill the dashboard
    await setDoc(doc(db, 'offerings', idOf(f.code) + 'A'), {
      semesterId: 's1', semesterName: 'Spring 2027', courseId: idOf(f.code), code: f.code, title: c.title, credit: c.credit,
      type: c.type, levelTerm: c.lt, category: c.category, section: 'A',
      teacherEmail: mine ? 'teacher1@pu.edu' : 'teacher2@pu.edu', teacherName: mine ? 'Md. Sample Teacher' : 'Second Teacher',
      status: f.code === 'EEE 3109' ? 'draft' : 'submitted', cos: c.cos, mapping: mappingDoc(f.mapping),
      students: f.students, assessments: f.assessments.map((a) => ({ ...a, name: { CT: 'Class Test', Assignt: 'Assignment', Mid: 'Mid Term Examination', Final: 'Term Final Examination', 'Lab Perf': 'Lab Performance', Quiz: 'Lab Quiz / Test', Viva: 'Lab Viva', Progress: 'Supervisor / Progress Evaluation', Report: 'Project Report', Defense: 'Presentation and Defense' }[a.key] || a.name })),
      results: null, updatedAt: new Date(),
    });
  }
});
await env.cleanup();
for (const e of ['admin@pu.edu', 'teacher1@pu.edu']) await createUser(e);

// ---------- browser
const browser = await chromium.launch();
async function open(query, name) {
  const ctx = await browser.newContext({ viewport: { width: 1440, height: 900 } });
  const page = await ctx.newPage();
  page.on('console', (m) => logs.push(`[${name}][${m.type()}] ${m.text()}`));
  page.on('pageerror', (e) => logs.push(`[${name}][pageerror] ${e.message}`));
  await page.goto(APP + query, { waitUntil: 'load' });
  await page.waitForTimeout(12000);
  return page;
}
async function shot(page, file) {
  await page.waitForTimeout(3000);
  await page.screenshot({ path: `${OUT}/${file}.png` });
}
async function semantics(page) {
  await page.evaluate(() => {
    const e = document.querySelector('flt-semantics-placeholder');
    if (e) e.click();
  });
  await page.waitForTimeout(1500);
}
async function click(page, text) {
  try {
    await page.getByText(text, { exact: false }).first().click({ timeout: 6000 });
  } catch (e) {
    try {
      await page.getByRole('tab', { name: text }).first().click({ timeout: 3000 });
    } catch (e2) {
      logs.push(`click failed "${text}": ${e2.message.split('\n')[0]}`);
    }
  }
}

let p = await open('', 'login');
await shot(p, '01-login');

p = await open('&as=admin@pu.edu&pw=' + encodeURIComponent(PW), 'admin');
await shot(p, '02-admin-dashboard');
await semantics(p);
for (const [label, file] of [['Batch PO', '02b-admin-batch-po'], ['Offerings', '03-admin-offerings'], ['Courses', '04-admin-courses'], ['Batches', '04b-admin-batches'], ['Staff', '05-admin-staff'], ['Settings', '06-admin-settings']]) {
  await click(p, label);
  await shot(p, file);
}

p = await open('&as=teacher1@pu.edu&pw=' + encodeURIComponent(PW), 'teacher');
await shot(p, '07-teacher-home');
// Flutter draws on a canvas, so click by position: first course card, then the four tabs.
await p.mouse.click(180, 205);
await shot(p, '08-course-overview');
for (const [x, file] of [[540, '09-students'], [900, '10-marks'], [1260, '11-results']]) {
  await p.mouse.click(x, 80);
  await shot(p, file);
}
await p.mouse.wheel(0, 700);
await shot(p, '12-results-scrolled');

await browser.close();
writeFileSync(`${OUT}/console.txt`, logs.join('\n'));
console.log(logs.filter((l) => /error|fail|exception/i.test(l)).join('\n') || 'no errors in console');
