// Browser smoke test: seeds a test server (php -S + SQLite, see tests/api/setup.php) with sample data,
// opens the built web app as admin and as teacher, and saves screenshots + console output for review.
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { chromium } from 'playwright';

const OUT = 'ci-logs/e2e';
mkdirSync(OUT, { recursive: true });
const APP = process.env.APP_URL || 'http://127.0.0.1:8099/obe/';
const PW = 'Passw0rd!2027';
const logs = [];

// ---------- seed data through the real API (admin signs in, creates staff, teachers register + verify)
const API = process.env.API_BASE || 'http://127.0.0.1:8099/obe/api/index.php';
async function call(action, body, token, query = {}) {
  const u = new URL(API);
  u.searchParams.set('action', action);
  for (const [k, v] of Object.entries(query)) u.searchParams.set(k, v);
  const r = await fetch(u, {
    method: body ? 'POST' : 'GET',
    headers: { ...(body ? { 'content-type': 'application/json' } : {}), ...(token ? { 'x-auth-token': token } : {}) },
    body: body ? JSON.stringify(body) : undefined,
  });
  const j = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error(`${action}: ${r.status} ${JSON.stringify(j)}`);
  return j;
}
const put = (t, coll, id, data) => call('put', { coll, id, data }, t);

const curriculum = JSON.parse(readFileSync('assets/curriculum.json', 'utf8'));
const fixtures = JSON.parse(readFileSync('test/fixtures/workbooks.json', 'utf8'));
const byCode = Object.fromEntries(curriculum.map((c) => [c.code, c]));
const idOf = (code) => code.replace(/[^A-Za-z0-9]/g, '').toUpperCase();
const mappingDoc = (rows) => Object.fromEntries(rows.map((r, k) => [String(k + 1), r]));

const admin = (await call('login', { email: 'admin@pu.edu', password: 'AdminPass!2027' })).token;
await put(admin, 'staff', 'teacher1@pu.edu', { name: 'Md. Sample Teacher', role: 'teacher', active: true });
await put(admin, 'staff', 'teacher2@pu.edu', { name: 'Second Teacher', role: 'teacher', active: true });
await put(admin, 'semesters', 's1', { name: 'Spring 2027' });
await put(admin, 'settings', 'global', {
  institution: 'Prime University', department: 'Department of Electrical and Electronic Engineering', threshold: 60,
  benchmarks: [{ pct: 50, level: 1, remark: 'Low' }, { pct: 60, level: 2, remark: 'Medium' }, { pct: 80, level: 3, remark: 'High' }],
  poTarget: 2, activeSemesterId: 's1',
});
const courseDocs = curriculum.map((c) => {
  const mapping = c.cos.map(() => Array(12).fill(0));
  for (const [k, pos] of Object.entries(c.map)) for (const p of pos) mapping[Number(k) - 1][p - 1] = 3;
  return { id: idOf(c.code), data: { code: c.code, title: c.title, credit: c.credit, type: c.type, levelTerm: c.lt, category: c.category, cos: c.cos, mapping: mappingDoc(mapping), note: c.note || '' } };
});
await call('batch_put', { coll: 'courses', docs: courseDocs }, admin);
let i = 0;
const offerings = [];
for (const f of fixtures) {
  const c = byCode[f.code];
  const mine = ['EEE 3109', 'EEE 3110'].includes(f.code);
  if (!mine && i++ % 3 !== 0) continue; // a third of the other courses, to fill the dashboard
  offerings.push({
    id: idOf(f.code) + 'A',
    data: {
      semesterId: 's1', semesterName: 'Spring 2027', courseId: idOf(f.code), code: f.code, title: c.title, credit: c.credit,
      type: c.type, levelTerm: c.lt, category: c.category, section: 'A',
      teacherEmail: mine ? 'teacher1@pu.edu' : 'teacher2@pu.edu', teacherName: mine ? 'Md. Sample Teacher' : 'Second Teacher',
      status: f.code === 'EEE 3109' ? 'draft' : 'submitted', cos: c.cos, mapping: mappingDoc(f.mapping),
      students: f.students, assessments: f.assessments.map((a) => ({ ...a, name: { CT: 'Class Test', Assignt: 'Assignment', Mid: 'Mid Term Examination', Final: 'Term Final Examination', 'Lab Perf': 'Lab Performance', Quiz: 'Lab Quiz / Test', Viva: 'Lab Viva', Progress: 'Supervisor / Progress Evaluation', Report: 'Project Report', Defense: 'Presentation and Defense' }[a.key] || a.name })),
      results: null,
    },
  });
}
await call('batch_put', { coll: 'offerings', docs: offerings }, admin);

// the teacher registers and verifies the email exactly like a real user (test mode returns the link token)
await call('register', { name: 'Md. Sample Teacher', email: 'teacher1@pu.edu', password: PW });
const vt = (await call('resend_verify', { email: 'teacher1@pu.edu' })).verifyToken;
await fetch(`${API}?action=verify&t=${vt}`);
const teacher = (await call('login', { email: 'teacher1@pu.edu', password: PW })).token;
logs.push('seeded: ' + courseDocs.length + ' courses, ' + offerings.length + ' offerings');

// ---------- browser
const browser = await chromium.launch();
async function open(token, name) {
  const ctx = await browser.newContext({ viewport: { width: 1440, height: 900 } });
  if (token) await ctx.addInitScript((t) => { try { localStorage.setItem('obe_token', t); } catch (e) {} }, token);
  const page = await ctx.newPage();
  page.on('console', (m) => logs.push(`[${name}][${m.type()}] ${m.text()}`));
  page.on('pageerror', (e) => logs.push(`[${name}][pageerror] ${e.message}`));
  await page.goto(APP, { waitUntil: 'load' });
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

let p = await open(null, 'login');
await shot(p, '01-login');

p = await open(admin, 'admin');
await shot(p, '02-admin-dashboard');
await semantics(p);
for (const [label, file] of [['Batch PO', '02b-admin-batch-po'], ['Offerings', '03-admin-offerings'], ['Courses', '04-admin-courses'], ['Batches', '04b-admin-batches'], ['Staff', '05-admin-staff'], ['Settings', '06-admin-settings']]) {
  await click(p, label);
  await shot(p, file);
}

p = await open(teacher, 'teacher');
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
