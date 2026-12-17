<?php
// PU EEE OBE system API.  Every request: index.php?action=<name>, JSON body, X-Auth-Token header after sign-in.
declare(strict_types=1);
require __DIR__ . '/lib.php';

cors();
$action = (string)($_GET['action'] ?? '');

try {
    switch ($action) {
        case 'health':
            db();
            out(['ok' => true]);
            break;
        case 'register': register(); break;
        case 'verify': verify_page(); break;
        case 'resend_verify': resend_verify(); break;
        case 'login': login(); break;
        case 'logout': logout(); break;
        case 'me': me(); break;
        case 'reset_request': reset_request(); break;
        case 'reset_form': reset_form(); break;
        case 'list': doc_list(); break;
        case 'get': doc_get(); break;
        case 'put': doc_put(); break;
        case 'update': doc_update(); break;
        case 'delete': doc_delete(); break;
        case 'batch_put': doc_batch_put(); break;
        case 'users': users_list(); break;
        case 'user_verify': user_verify(); break;
        default: fail('Unknown request.', 404);
    }
} catch (Throwable $e) {
    error_log('obe api: ' . $e->getMessage());
    fail('Server problem. Please try again in a moment.', 500);
}

function require_post(): array
{
    if (($_SERVER['REQUEST_METHOD'] ?? '') !== 'POST') {
        fail('POST request needed.', 405);
    }
    return body();
}

// ---------------------------------------------------------------- accounts

function send_verification(int $uid, string $email, string $name): ?string
{
    $t = store_token('obe_verify', $uid, 2 * 86400);
    $link = app_url() . 'api/index.php?action=verify&t=' . $t;
    send_mail($email, 'PU EEE OBE: verify your email', "Dear {$name},\r\n\r\nPlease open this link to verify your email address for the PU EEE OBE system (valid for 2 days):\r\n\r\n"
        . $link . "\r\n\r\nIf you did not register, ignore this email.");
    return $t;
}

function register(): void
{
    $b = require_post();
    $name = str_param($b, 'name', 120);
    $email = norm_email(str_param($b, 'email', 190));
    $pass = is_string($b['password'] ?? null) ? $b['password'] : '';
    if (!filter_var($email, FILTER_VALIDATE_EMAIL)) {
        fail('Email address is not valid.');
    }
    if (mb_strlen($pass) < 8 || strlen($pass) > 200) {
        fail('Use at least 8 characters for the password.');
    }
    if (count_attempts('register', 'ip', client_ip(), 60) >= 20) {
        fail('Too many attempts. Please wait a while.', 429);
    }
    record_attempt('register', $email);
    // only people the admin has added to the staff list can register
    $staff = load_doc('staff', $email);
    if ($staff === null || ($staff['data']['active'] ?? true) === false) {
        fail('This email is not on the staff list. Ask the OBE admin to add it first, then register again.', 403);
    }
    if ($name === '') {
        $name = (string)($staff['data']['name'] ?? '');
    }
    if ($name === '') {
        $name = $email;
    }
    $st = db()->prepare('SELECT id FROM obe_users WHERE email = ?');
    $st->execute([$email]);
    if ($st->fetch()) {
        fail('This email already has an account. Use "Sign in" or "Forgot password".', 409);
    }
    db()->prepare('INSERT INTO obe_users (name, email, password_hash, verified, created_at, updated_at) VALUES (?, ?, ?, 0, ?, ?)')
        ->execute([$name, $email, password_hash($pass, PASSWORD_DEFAULT), now(), now()]);
    $uid = (int)db()->lastInsertId();
    $t = send_verification($uid, $email, $name);
    $res = ['ok' => true, 'needsVerify' => true, 'message' => 'Account created. A verification link was sent to ' . $email . ' (check Spam too).'];
    if (config_value('test_mode', false) === true) {
        $res['verifyToken'] = $t;
    }
    out($res);
}

function verify_page(): void
{
    $t = (string)($_GET['t'] ?? '');
    $ok = false;
    if (preg_match('/^[a-f0-9]{64}$/', $t)) {
        $st = db()->prepare('SELECT user_id FROM obe_verify WHERE token_hash = ? AND expires_at > ?');
        $st->execute([hash('sha256', $t), now()]);
        $row = $st->fetch();
        if ($row) {
            db()->prepare('UPDATE obe_users SET verified = 1, updated_at = ? WHERE id = ?')->execute([now(), (int)$row['user_id']]);
            db()->prepare('DELETE FROM obe_verify WHERE user_id = ?')->execute([(int)$row['user_id']]);
            $ok = true;
        }
    }
    if ($ok) {
        html_page('Email verified', '<h1>Email verified</h1><p class="ok">Your email is verified. You can sign in now.</p><p><a href="' . htmlspecialchars(app_url()) . '">Open the OBE system</a></p>');
    }
    html_page('Link not valid', '<h1>This link does not work</h1><p>It has expired or was already used. Open the system, sign in, and press "Send again".</p><p><a href="' . htmlspecialchars(app_url()) . '">Open the OBE system</a></p>');
}

function resend_verify(): void
{
    $b = require_post();
    $email = norm_email(str_param($b, 'email', 190));
    $msg = 'If this email has an unverified account, a new verification link was sent (check Spam too).';
    $res = ['ok' => true, 'message' => $msg];
    if (count_attempts('verify', 'ip', client_ip(), 60) >= 10 || count_attempts('verify', 'email', $email, 60) >= 3) {
        out($res);
    }
    record_attempt('verify', $email);
    $st = db()->prepare('SELECT id, name, verified FROM obe_users WHERE email = ?');
    $st->execute([$email]);
    $u = $st->fetch();
    if ($u && (int)$u['verified'] !== 1) {
        $t = send_verification((int)$u['id'], $email, (string)$u['name']);
        if (config_value('test_mode', false) === true) {
            $res['verifyToken'] = $t;
        }
    }
    out($res);
}

function profile_of(array $u): array
{
    return ['email' => $u['email'], 'name' => $u['name'], 'verified' => $u['verified']];
}

function login(): void
{
    $b = require_post();
    $email = norm_email(str_param($b, 'email', 190));
    $pass = is_string($b['password'] ?? null) ? $b['password'] : '';
    if (count_attempts('login_fail', 'email', $email, 15) >= 8 || count_attempts('login_fail', 'ip', client_ip(), 15) >= 30) {
        fail('Too many wrong passwords. Please try again after 15 minutes.', 429);
    }
    $st = db()->prepare('SELECT id, email, name, password_hash, verified FROM obe_users WHERE email = ?');
    $st->execute([$email]);
    $u = $st->fetch();
    if (!$u || !password_verify($pass, (string)$u['password_hash'])) {
        record_attempt('login_fail', $email);
        fail('Email or password is wrong.', 401);
    }
    $u['id'] = (int)$u['id'];
    $u['verified'] = (int)$u['verified'] === 1;
    if (!$u['verified']) {
        fail('Please verify your email first. Open the link we sent you, or press "Send again".', 403, ['needsVerify' => true]);
    }
    if (password_needs_rehash((string)$u['password_hash'], PASSWORD_DEFAULT)) {
        db()->prepare('UPDATE obe_users SET password_hash = ? WHERE id = ?')->execute([password_hash($pass, PASSWORD_DEFAULT), $u['id']]);
    }
    out(['token' => issue_token($u['id']), 'profile' => profile_of($u)]);
}

function logout(): void
{
    require_post();
    $t = (string)($_SERVER['HTTP_X_AUTH_TOKEN'] ?? '');
    if (preg_match('/^[a-f0-9]{64}$/', $t)) {
        db()->prepare('DELETE FROM obe_tokens WHERE token_hash = ?')->execute([hash('sha256', $t)]);
    }
    out(['ok' => true]);
}

function me(): void
{
    $u = require_login();
    $staff = staff_entry($u);
    out(['profile' => profile_of($u), 'staff' => $staff]);
}

function reset_request(): void
{
    $b = require_post();
    $email = norm_email(str_param($b, 'email', 190));
    $msg = 'If this email has an account, a password reset link was sent (check Spam too).';
    if (!filter_var($email, FILTER_VALIDATE_EMAIL)) {
        fail('Email address is not valid.');
    }
    $res = ['ok' => true, 'message' => $msg];
    if (count_attempts('reset', 'ip', client_ip(), 60) >= 10 || count_attempts('reset', 'email', $email, 60) >= 3) {
        out($res);
    }
    record_attempt('reset', $email);
    $st = db()->prepare('SELECT id, name FROM obe_users WHERE email = ?');
    $st->execute([$email]);
    $u = $st->fetch();
    if ($u) {
        $t = store_token('obe_resets', (int)$u['id'], 3600);
        $link = app_url() . 'api/index.php?action=reset_form&t=' . $t;
        send_mail($email, 'PU EEE OBE: reset your password', "Dear {$u['name']},\r\n\r\nOpen this link to set a new password (valid for 1 hour):\r\n\r\n" . $link . "\r\n\r\nIf you did not ask for this, ignore this email.");
        if (config_value('test_mode', false) === true) {
            $res['resetToken'] = $t;
        }
    }
    out($res);
}

function reset_form(): void
{
    $t = (string)($_GET['t'] ?? $_POST['t'] ?? '');
    $uid = 0;
    if (preg_match('/^[a-f0-9]{64}$/', $t)) {
        $st = db()->prepare('SELECT user_id FROM obe_resets WHERE token_hash = ? AND expires_at > ?');
        $st->execute([hash('sha256', $t), now()]);
        $row = $st->fetch();
        if ($row) {
            $uid = (int)$row['user_id'];
        }
    }
    $app = htmlspecialchars(app_url());
    if ($uid === 0) {
        html_page('Link not valid', '<h1>This link does not work</h1><p>It has expired or was already used. Press "Forgot password?" in the app again.</p><p><a href="' . $app . '">Open the OBE system</a></p>');
    }
    $error = '';
    if (($_SERVER['REQUEST_METHOD'] ?? '') === 'POST') {
        $p1 = (string)($_POST['p1'] ?? '');
        $p2 = (string)($_POST['p2'] ?? '');
        if (mb_strlen($p1) < 8 || strlen($p1) > 200) {
            $error = 'Use at least 8 characters for the password.';
        } elseif ($p1 !== $p2) {
            $error = 'The two passwords do not match.';
        } else {
            $pdo = db();
            $pdo->beginTransaction();
            // opening the emailed link also proves the email address
            $pdo->prepare('UPDATE obe_users SET password_hash = ?, verified = 1, updated_at = ? WHERE id = ?')->execute([password_hash($p1, PASSWORD_DEFAULT), now(), $uid]);
            $pdo->prepare('DELETE FROM obe_resets WHERE user_id = ?')->execute([$uid]);
            $pdo->prepare('DELETE FROM obe_tokens WHERE user_id = ?')->execute([$uid]);
            $pdo->commit();
            html_page('Password changed', '<h1>Password changed</h1><p class="ok">Sign in with the new password.</p><p><a href="' . $app . '">Open the OBE system</a></p>');
        }
    }
    html_page('New password', '<h1>Set a new password</h1>'
        . ($error ? '<p class="err">' . htmlspecialchars($error) . '</p>' : '')
        . '<form method="post" action="?action=reset_form"><input type="hidden" name="t" value="' . htmlspecialchars($t) . '">'
        . '<label for="p1">New password</label><input id="p1" name="p1" type="password" minlength="8" required autocomplete="new-password">'
        . '<label for="p2">Repeat it</label><input id="p2" name="p2" type="password" minlength="8" required autocomplete="new-password">'
        . '<button type="submit">Change password</button></form>');
}

// ---------------------------------------------------------------- documents with the access rules of the old firestore.rules

/** Signed-in, verified and on the active staff list; returns [user, staffEntry, isAdmin]. */
function require_staff(): array
{
    $u = require_login();
    $s = staff_entry($u);
    if ($s === null) {
        fail('Access not granted. You are not on the staff list, or your email is not verified.', 403);
    }
    return [$u, $s, is_admin_entry($s)];
}

function can_read(string $coll, array $doc, array $u, bool $admin): bool
{
    if ($admin) {
        return true;
    }
    switch ($coll) {
        case 'staff':
            return $doc['id'] === norm_email($u['email']);
        case 'offerings':
            return mb_strtolower((string)($doc['data']['teacherEmail'] ?? '')) === norm_email($u['email']);
        default: // settings, semesters, courses, batches
            return true;
    }
}

function doc_out(array $d): array
{
    return ['id' => $d['id'], 'data' => (object)$d['data']];
}

function doc_list(): void
{
    [$u, , $admin] = require_staff();
    $coll = valid_coll((string)($_GET['coll'] ?? ''));
    $sql = 'SELECT id, data FROM obe_docs WHERE coll = ?';
    $args = [$coll];
    if ($coll === 'staff' && !$admin) {
        $sql .= ' AND id = ?';
        $args[] = norm_email($u['email']);
    }
    if ($coll === 'offerings') {
        if (!$admin) {
            $sql .= ' AND teacher_email = ?';
            $args[] = norm_email($u['email']);
        } elseif (($_GET['teacher'] ?? '') !== '') {
            $sql .= ' AND teacher_email = ?';
            $args[] = norm_email((string)$_GET['teacher']);
        }
        if (($_GET['semesterId'] ?? '') !== '') {
            $sql .= ' AND semester_id = ?';
            $args[] = (string)$_GET['semesterId'];
        }
    }
    $sql .= ' ORDER BY id';
    $st = db()->prepare($sql);
    $st->execute($args);
    $docs = [];
    foreach ($st->fetchAll() as $r) {
        $d = json_decode((string)$r['data'], true);
        $docs[] = ['id' => $r['id'], 'data' => (object)(is_array($d) ? $d : [])];
    }
    out_etag(['docs' => $docs]);
}

function doc_get(): void
{
    [$u, , $admin] = require_staff();
    $coll = valid_coll((string)($_GET['coll'] ?? ''));
    $id = valid_id((string)($_GET['id'] ?? ''));
    $d = load_doc($coll, $id);
    if ($d !== null && !can_read($coll, $d, $u, $admin)) {
        fail('You do not have access to this record.', 403);
    }
    // the staff gate of the app reads its own entry before the user is known to be staff
    out_etag(['doc' => $d === null ? null : doc_out($d)]);
}

function doc_put(): void
{
    $b = require_post();
    [$u, , $admin] = require_staff();
    if (!$admin) {
        fail('Only the OBE admin can do this.', 403);
    }
    $coll = valid_coll(str_param($b, 'coll', 20));
    $data = $b['data'] ?? null;
    if (!is_array($data)) {
        fail('Data is missing.');
    }
    $id = isset($b['id']) && $b['id'] !== '' ? valid_id((string)$b['id']) : bin2hex(random_bytes(10));
    $old = load_doc($coll, $id);
    if (!empty($b['create']) && $old !== null) {
        fail('This record already exists.', 409);
    }
    if ($coll === 'staff') {
        $data['email'] = $id = norm_email($id);
        $old = load_doc($coll, $id);
    }
    if (!empty($b['merge']) && $old !== null) {
        $data = array_replace($old['data'], $data);
    }
    $data['updatedAt'] = iso_now();
    $data['createdAt'] = $old['data']['createdAt'] ?? iso_now();
    save_doc($coll, $id, $data, $old !== null);
    out(['ok' => true, 'id' => $id]);
}

function doc_update(): void
{
    $b = require_post();
    [$u, , $admin] = require_staff();
    $coll = valid_coll(str_param($b, 'coll', 20));
    $id = valid_id((string)($b['id'] ?? ''));
    $patch = $b['data'] ?? null;
    if (!is_array($patch)) {
        fail('Data is missing.');
    }
    $old = load_doc($coll, $id);
    if ($old === null) {
        fail('Record not found.', 404);
    }
    if (!$admin) {
        // a teacher may only touch their own draft offering, and only the work fields
        $mine = $coll === 'offerings' && mb_strtolower((string)($old['data']['teacherEmail'] ?? '')) === norm_email($u['email']);
        if (!$mine) {
            fail('You do not have access to this record.', 403);
        }
        if (($old['data']['status'] ?? 'draft') !== 'draft') {
            fail('This course is already submitted. Ask the OBE admin to reopen it.', 403);
        }
        foreach (array_keys($patch) as $k) {
            if (!in_array($k, TEACHER_FIELDS, true)) {
                fail('You are not allowed to change "' . $k . '".', 403);
            }
        }
        if (isset($patch['status']) && !in_array($patch['status'], ['draft', 'submitted'], true)) {
            fail('Invalid status.', 403);
        }
        $patch['updatedBy'] = norm_email($u['email']);
    }
    $data = array_replace($old['data'], $patch);
    $data['updatedAt'] = iso_now();
    if ($coll === 'offerings' && ($patch['status'] ?? '') === 'submitted') {
        $data['submittedAt'] = iso_now();
    }
    save_doc($coll, $id, $data, true);
    out(['ok' => true, 'id' => $id]);
}

function doc_delete(): void
{
    $b = require_post();
    [, , $admin] = require_staff();
    if (!$admin) {
        fail('Only the OBE admin can do this.', 403);
    }
    $coll = valid_coll(str_param($b, 'coll', 20));
    $id = valid_id((string)($b['id'] ?? ''));
    db()->prepare('DELETE FROM obe_docs WHERE coll = ? AND id = ?')->execute([$coll, $id]);
    out(['ok' => true]);
}

/** Admin: many documents at once (curriculum import). skipExisting leaves records that are already there. */
function doc_batch_put(): void
{
    $b = require_post();
    [, , $admin] = require_staff();
    if (!$admin) {
        fail('Only the OBE admin can do this.', 403);
    }
    $coll = valid_coll(str_param($b, 'coll', 20));
    $docs = $b['docs'] ?? null;
    if (!is_array($docs) || count($docs) > 1000) {
        fail('Documents are missing or too many.');
    }
    $skip = !empty($b['skipExisting']);
    $n = 0;
    $pdo = db();
    $pdo->beginTransaction();
    foreach ($docs as $d) {
        if (!is_array($d) || !is_array($d['data'] ?? null)) {
            continue;
        }
        $id = valid_id((string)($d['id'] ?? ''));
        $old = load_doc($coll, $id);
        if ($old !== null && $skip) {
            continue;
        }
        $data = $d['data'];
        $data['updatedAt'] = iso_now();
        $data['createdAt'] = $old['data']['createdAt'] ?? iso_now();
        save_doc($coll, $id, $data, $old !== null);
        $n++;
    }
    $pdo->commit();
    out(['ok' => true, 'count' => $n]);
}

// ---------------------------------------------------------------- admin: registered users

function users_list(): void
{
    [, , $admin] = require_staff();
    if (!$admin) {
        fail('Only the OBE admin can do this.', 403);
    }
    $rows = db()->query('SELECT email, name, verified, created_at FROM obe_users ORDER BY email')->fetchAll();
    out(['users' => array_map(fn($r) => ['email' => $r['email'], 'name' => $r['name'], 'verified' => (int)$r['verified'] === 1, 'createdAt' => $r['created_at']], $rows)]);
}

/** Admin: mark an email as verified by hand (when the verification email does not arrive). */
function user_verify(): void
{
    $b = require_post();
    [, , $admin] = require_staff();
    if (!$admin) {
        fail('Only the OBE admin can do this.', 403);
    }
    $email = norm_email(str_param($b, 'email', 190));
    $st = db()->prepare('UPDATE obe_users SET verified = 1, updated_at = ? WHERE email = ?');
    $st->execute([now(), $email]);
    out(['ok' => true, 'changed' => $st->rowCount()]);
}
