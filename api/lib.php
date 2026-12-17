<?php
// PU EEE OBE system - API library (PHP 7.4+ / 8.x, MySQL 5.7+ / MariaDB 10.3+).
// The same code also runs on SQLite, which is only used by the automatic tests.
declare(strict_types=1);

// Sites that may call this API from another address (the app itself runs on the same address).
const ALLOWED_ORIGINS = [
    'https://batscompany.com',
    'https://www.batscompany.com',
    'https://nazmulislam1581.github.io',
];
const TOKEN_DAYS = 30;                 // how long a login lasts
const MAX_DOC_BYTES = 6000000;         // biggest single document (a course with all its marks)
const MAX_BODY_BYTES = 8000000;
const COLLECTIONS = ['settings', 'staff', 'semesters', 'courses', 'batches', 'offerings'];
// a teacher may change only these fields of an offering of theirs (same list as the old firestore.rules)
const TEACHER_FIELDS = ['students', 'assessments', 'results', 'status', 'updatedAt', 'submittedAt', 'updatedBy'];

function cors(): void
{
    $origin = $_SERVER['HTTP_ORIGIN'] ?? '';
    if (in_array($origin, ALLOWED_ORIGINS, true)) {
        header('Access-Control-Allow-Origin: ' . $origin);
        header('Vary: Origin');
        header('Access-Control-Allow-Headers: Content-Type, X-Auth-Token, If-None-Match');
        header('Access-Control-Allow-Methods: GET, POST, OPTIONS');
        header('Access-Control-Expose-Headers: ETag');
        header('Access-Control-Max-Age: 86400');
    }
    if (($_SERVER['REQUEST_METHOD'] ?? '') === 'OPTIONS') {
        http_response_code(204);
        exit;
    }
}

function out(array $data, int $code = 200): void
{
    http_response_code($code);
    header('Content-Type: application/json; charset=utf-8');
    header('Cache-Control: no-store');
    header('X-Content-Type-Options: nosniff');
    echo json_encode($data, JSON_UNESCAPED_UNICODE | JSON_PARTIAL_OUTPUT_ON_ERROR);
    exit;
}

/** JSON answer with an ETag: when the browser already has exactly this answer, send 304 and no body. */
function out_etag(array $data): void
{
    $json = json_encode($data, JSON_UNESCAPED_UNICODE | JSON_PARTIAL_OUTPUT_ON_ERROR);
    $etag = '"' . md5((string)$json) . '"';
    header('ETag: ' . $etag);
    header('Cache-Control: private, no-cache');
    header('X-Content-Type-Options: nosniff');
    if (trim((string)($_SERVER['HTTP_IF_NONE_MATCH'] ?? '')) === $etag) {
        http_response_code(304);
        exit;
    }
    http_response_code(200);
    header('Content-Type: application/json; charset=utf-8');
    echo $json;
    exit;
}

function fail(string $message, int $code = 400, array $extra = []): void
{
    out(['error' => $message] + $extra, $code);
}

function config_path(): string
{
    return __DIR__ . '/config.php';
}

function db(): PDO
{
    static $pdo = null;
    if ($pdo instanceof PDO) {
        return $pdo;
    }
    if (!is_file(config_path())) {
        fail('The server is not set up yet. Open api/install.php and set up the database.', 503);
    }
    $c = require config_path();
    if (($c['driver'] ?? 'mysql') === 'sqlite') {
        $pdo = connect_sqlite((string)$c['path']);
    } else {
        $pdo = connect((string)$c['host'], (string)$c['name'], (string)$c['user'], (string)$c['pass']);
    }
    return $pdo;
}

function config_value(string $key, $default = null)
{
    static $c = null;
    if ($c === null) {
        $c = is_file(config_path()) ? (array)require config_path() : [];
    }
    return $c[$key] ?? $default;
}

function connect(string $host, string $name, string $user, string $pass): PDO
{
    $pdo = new PDO(
        "mysql:host={$host};dbname={$name};charset=utf8mb4",
        $user,
        $pass,
        [
            PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION,
            PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC,
            PDO::ATTR_EMULATE_PREPARES => false,
        ]
    );
    $pdo->exec("SET time_zone = '+00:00'");
    return $pdo;
}

function connect_sqlite(string $path): PDO
{
    return new PDO('sqlite:' . $path, null, null, [
        PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION,
        PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC,
    ]);
}

/** Creates the tables (nothing changes when they exist). All table names start with obe_. */
function create_schema(PDO $pdo): void
{
    $sqlite = $pdo->getAttribute(PDO::ATTR_DRIVER_NAME) === 'sqlite';
    $opts = $sqlite ? '' : 'ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci';
    $id = $sqlite ? 'INTEGER PRIMARY KEY AUTOINCREMENT' : 'INT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY';
    $text = $sqlite ? 'TEXT' : 'LONGTEXT';
    $pdo->exec("CREATE TABLE IF NOT EXISTS obe_users (
        id $id,
        name VARCHAR(120) NOT NULL,
        email VARCHAR(190) NOT NULL,
        password_hash VARCHAR(255) NOT NULL,
        verified TINYINT NOT NULL DEFAULT 0,
        created_at VARCHAR(19) NOT NULL,
        updated_at VARCHAR(19) NOT NULL,
        UNIQUE (email)
    ) $opts");
    foreach (['obe_tokens', 'obe_resets', 'obe_verify'] as $t) {
        $pdo->exec("CREATE TABLE IF NOT EXISTS $t (
            token_hash CHAR(64) NOT NULL PRIMARY KEY,
            user_id INT NOT NULL,
            expires_at VARCHAR(19) NOT NULL
        ) $opts");
    }
    $pdo->exec("CREATE TABLE IF NOT EXISTS obe_attempts (
        id $id,
        kind VARCHAR(16) NOT NULL,
        ip VARCHAR(45) NOT NULL,
        email VARCHAR(190) NOT NULL DEFAULT '',
        at VARCHAR(19) NOT NULL
    ) $opts");
    $pdo->exec("CREATE TABLE IF NOT EXISTS obe_docs (
        coll VARCHAR(20) NOT NULL,
        id VARCHAR(120) NOT NULL,
        data $text NOT NULL,
        teacher_email VARCHAR(190) NULL,
        semester_id VARCHAR(120) NULL,
        created_at VARCHAR(19) NOT NULL,
        updated_at VARCHAR(19) NOT NULL,
        PRIMARY KEY (coll, id)
    ) $opts");
    if (!$sqlite) {
        // ignore "already exists" on repeated setups
        foreach ([
            'CREATE INDEX k_teacher ON obe_docs (coll, teacher_email)',
            'CREATE INDEX k_semester ON obe_docs (coll, semester_id)',
            'CREATE INDEX k_att_ip ON obe_attempts (kind, ip, at)',
            'CREATE INDEX k_att_email ON obe_attempts (kind, email, at)',
        ] as $sql) {
            try {
                $pdo->exec($sql);
            } catch (Throwable $e) {
            }
        }
    }
}

/** Setup helper: the first admin (already verified) and its staff entry. */
function create_admin(PDO $pdo, string $name, string $email, string $password): void
{
    $email = norm_email($email);
    $now = now();
    $st = $pdo->prepare('SELECT id FROM obe_users WHERE email = ?');
    $st->execute([$email]);
    if ($st->fetch()) {
        $pdo->prepare('UPDATE obe_users SET name = ?, password_hash = ?, verified = 1, updated_at = ? WHERE email = ?')
            ->execute([$name, password_hash($password, PASSWORD_DEFAULT), $now, $email]);
    } else {
        $pdo->prepare('INSERT INTO obe_users (name, email, password_hash, verified, created_at, updated_at) VALUES (?, ?, ?, 1, ?, ?)')
            ->execute([$name, $email, password_hash($password, PASSWORD_DEFAULT), $now, $now]);
    }
    $data = json_encode(['email' => $email, 'name' => $name, 'role' => 'admin', 'active' => true, 'createdAt' => iso_now(), 'updatedAt' => iso_now()], JSON_UNESCAPED_UNICODE);
    $st = $pdo->prepare("SELECT id FROM obe_docs WHERE coll = 'staff' AND id = ?");
    $st->execute([$email]);
    if ($st->fetch()) {
        $pdo->prepare("UPDATE obe_docs SET data = ?, updated_at = ? WHERE coll = 'staff' AND id = ?")->execute([$data, $now, $email]);
    } else {
        $pdo->prepare("INSERT INTO obe_docs (coll, id, data, teacher_email, semester_id, created_at, updated_at) VALUES ('staff', ?, ?, NULL, NULL, ?, ?)")
            ->execute([$email, $data, $now, $now]);
    }
}

function now(): string
{
    return gmdate('Y-m-d H:i:s');
}

function iso_now(): string
{
    return gmdate('Y-m-d\TH:i:s\Z');
}

function client_ip(): string
{
    return substr((string)($_SERVER['REMOTE_ADDR'] ?? ''), 0, 45);
}

function body(): array
{
    $raw = file_get_contents('php://input');
    if ($raw !== false && strlen($raw) > MAX_BODY_BYTES) {
        fail('The request is too big.', 413);
    }
    $j = json_decode($raw ?: '{}', true);
    return is_array($j) ? $j : [];
}

function str_param(array $b, string $key, int $max): string
{
    $v = $b[$key] ?? '';
    return is_string($v) ? mb_substr(trim($v), 0, $max) : '';
}

function norm_email(string $e): string
{
    return mb_strtolower(trim($e));
}

function new_token(): string
{
    return bin2hex(random_bytes(32));
}

function store_token(string $table, int $userId, int $seconds): string
{
    $t = new_token();
    db()->prepare("INSERT INTO $table (token_hash, user_id, expires_at) VALUES (?, ?, ?)")
        ->execute([hash('sha256', $t), $userId, gmdate('Y-m-d H:i:s', time() + $seconds)]);
    return $t;
}

function issue_token(int $userId): string
{
    return store_token('obe_tokens', $userId, TOKEN_DAYS * 86400);
}

/** The signed-in user (id, email, name, verified); 401 when the token is missing or expired. */
function require_login(): array
{
    $t = (string)($_SERVER['HTTP_X_AUTH_TOKEN'] ?? '');
    if (!preg_match('/^[a-f0-9]{64}$/', $t)) {
        fail('You are not signed in. Please sign in again.', 401);
    }
    $st = db()->prepare('SELECT u.id, u.email, u.name, u.verified FROM obe_tokens t JOIN obe_users u ON u.id = t.user_id WHERE t.token_hash = ? AND t.expires_at > ?');
    $st->execute([hash('sha256', $t), now()]);
    $u = $st->fetch();
    if (!$u) {
        fail('Your session has expired. Please sign in again.', 401);
    }
    $u['id'] = (int)$u['id'];
    $u['verified'] = (int)$u['verified'] === 1;
    return $u;
}

function count_attempts(string $kind, string $field, string $value, int $minutes): int
{
    $col = $field === 'email' ? 'email' : 'ip';
    $st = db()->prepare("SELECT COUNT(*) AS n FROM obe_attempts WHERE kind = ? AND $col = ? AND at > ?");
    $st->execute([$kind, $value, gmdate('Y-m-d H:i:s', time() - $minutes * 60)]);
    return (int)$st->fetch()['n'];
}

function record_attempt(string $kind, string $email = ''): void
{
    db()->prepare('INSERT INTO obe_attempts (kind, ip, email, at) VALUES (?, ?, ?, ?)')->execute([$kind, client_ip(), $email, now()]);
    if (random_int(1, 50) === 1) {
        $n = now();
        db()->prepare('DELETE FROM obe_attempts WHERE at < ?')->execute([gmdate('Y-m-d H:i:s', time() - 86400)]);
        foreach (['obe_tokens', 'obe_resets', 'obe_verify'] as $t) {
            db()->prepare("DELETE FROM $t WHERE expires_at < ?")->execute([$n]);
        }
    }
}

// ---------------------------------------------------------------- documents (the old Firestore collections)

function valid_coll(string $c): string
{
    if (!in_array($c, COLLECTIONS, true)) {
        fail('Unknown collection.', 400);
    }
    return $c;
}

function valid_id(string $id): string
{
    if (!preg_match('/^[A-Za-z0-9._@+\-]{1,120}$/', $id)) {
        fail('Invalid document id.', 400);
    }
    return $id;
}

function load_doc(string $coll, string $id): ?array
{
    $st = db()->prepare('SELECT id, data, teacher_email, semester_id FROM obe_docs WHERE coll = ? AND id = ?');
    $st->execute([$coll, $id]);
    $r = $st->fetch();
    if (!$r) {
        return null;
    }
    $d = json_decode((string)$r['data'], true);
    return ['id' => $r['id'], 'data' => is_array($d) ? $d : []];
}

function save_doc(string $coll, string $id, array $data, bool $exists): void
{
    $json = json_encode($data, JSON_UNESCAPED_UNICODE);
    if ($json === false || strlen($json) > MAX_DOC_BYTES) {
        fail('The data is too big.', 413);
    }
    $teacher = $coll === 'offerings' ? mb_strtolower((string)($data['teacherEmail'] ?? '')) : null;
    $sem = $coll === 'offerings' ? (string)($data['semesterId'] ?? '') : null;
    if ($teacher === '') {
        $teacher = null;
    }
    $n = now();
    if ($exists) {
        db()->prepare('UPDATE obe_docs SET data = ?, teacher_email = ?, semester_id = ?, updated_at = ? WHERE coll = ? AND id = ?')
            ->execute([$json, $teacher, $sem, $n, $coll, $id]);
    } else {
        db()->prepare('INSERT INTO obe_docs (coll, id, data, teacher_email, semester_id, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?)')
            ->execute([$coll, $id, $json, $teacher, $sem, $n, $n]);
    }
}

/** The staff entry of a signed-in, verified user (null when not on the list or inactive). */
function staff_entry(array $user): ?array
{
    if (!$user['verified']) {
        return null;
    }
    $d = load_doc('staff', norm_email($user['email']));
    if ($d === null || ($d['data']['active'] ?? true) === false) {
        return null;
    }
    return $d['data'];
}

function is_admin_entry(?array $staff): bool
{
    return $staff !== null && ($staff['role'] ?? '') === 'admin';
}

function html_page(string $title, string $body): void
{
    header('Content-Type: text/html; charset=utf-8');
    header('Cache-Control: no-store');
    header("Content-Security-Policy: default-src 'none'; style-src 'unsafe-inline'; form-action 'self'");
    echo '<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">'
        . '<title>' . htmlspecialchars($title) . '</title><style>'
        . 'body{font-family:Arial,Helvetica,sans-serif;background:#F2F6FA;color:#1E2630;display:flex;justify-content:center;padding:40px 16px}'
        . '.card{background:#fff;border:1px solid #BCCBDB;border-radius:12px;padding:24px;max-width:440px;width:100%}'
        . 'h1{color:#1F4E79;font-size:21px;margin:0 0 12px}label{display:block;margin:12px 0 4px}'
        . 'input{width:100%;box-sizing:border-box;padding:10px;border:1px solid #BCCBDB;border-radius:8px;font-size:16px}'
        . 'button{margin-top:16px;width:100%;padding:12px;background:#1F4E79;color:#fff;border:0;border-radius:8px;font-size:16px;cursor:pointer}'
        . '.err{color:#B3261E}.ok{color:#1F4E79}a{color:#1F4E79}</style></head><body><div class="card">'
        . $body . '</div></body></html>';
    exit;
}

function app_url(): string
{
    // the folder that holds the app = the parent of api/
    $dir = rtrim(dirname(dirname((string)($_SERVER['SCRIPT_NAME'] ?? '/obe/api/index.php'))), '/');
    $proto = (!empty($_SERVER['HTTPS']) && $_SERVER['HTTPS'] !== 'off') ? 'https' : 'http';
    return $proto . '://' . ($_SERVER['HTTP_HOST'] ?? 'localhost') . $dir . '/';
}

function send_mail(string $to, string $subject, string $text): void
{
    if (config_value('test_mode', false) === true) {
        return; // automatic tests read the token from the answer instead
    }
    $host = preg_replace('/:\d+$/', '', (string)($_SERVER['HTTP_HOST'] ?? 'localhost'));
    $host = preg_replace('/^www\./', '', (string)$host);
    $headers = "From: PU EEE OBE <noreply@{$host}>\r\nMIME-Version: 1.0\r\nContent-Type: text/plain; charset=UTF-8\r\nContent-Transfer-Encoding: 8bit";
    @mail($to, '=?UTF-8?B?' . base64_encode($subject) . '?=', $text, $headers);
}
