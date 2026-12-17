<?php
// Test helper: prepares a fresh SQLite database for the API tests (never used in production).
// usage: php tests/api/setup.php <dir> [config-file-to-write]
declare(strict_types=1);
require __DIR__ . '/../../api/lib.php';

$dir = $argv[1] ?? sys_get_temp_dir() . '/obe-test';
@mkdir($dir, 0777, true);
$file = $dir . '/test.sqlite';
@unlink($file);
$pdo = connect_sqlite($file);
create_schema($pdo);
create_admin($pdo, 'OBE Admin', 'admin@pu.edu', 'AdminPass!2027');
$cfg = "<?php\nreturn " . var_export(['driver' => 'sqlite', 'path' => $file, 'test_mode' => true], true) . ";\n";
file_put_contents($argv[2] ?? __DIR__ . '/../../api/config.php', $cfg);
echo "ready: $file\n";
