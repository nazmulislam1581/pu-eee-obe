<?php
// PU EEE OBE system - one-time setup.
// In cPanel > MySQL Databases create a database and a user, give the user ALL PRIVILEGES on it,
// then open this page and fill it in. It creates the tables, the first admin account, and api/config.php.
// After the setup this page cannot change anything.
declare(strict_types=1);
require __DIR__ . '/lib.php';

if (is_file(config_path())) {
    try {
        create_schema(db()); // adds tables that a newer version needs
        html_page('Setup finished', '<h1>Setup is already done</h1><p class="ok">The database connection works.</p><p><a href="../">Open the OBE system</a></p>');
    } catch (Throwable $e) {
        error_log('obe install: ' . $e->getMessage());
        html_page('Problem', '<h1>Cannot reach the database</h1><p class="err">Check the details inside api/config.php against cPanel. To set up again, delete api/config.php in File Manager and open this page again (your data is not deleted).</p>');
    }
}

$error = '';
$vals = ['name' => 'batscompany_obe', 'user' => 'batscompany_obe', 'aname' => '', 'aemail' => ''];
if (($_SERVER['REQUEST_METHOD'] ?? '') === 'POST') {
    $name = trim((string)($_POST['name'] ?? ''));
    $user = trim((string)($_POST['user'] ?? ''));
    $pass = (string)($_POST['pass'] ?? '');
    $aname = trim((string)($_POST['aname'] ?? ''));
    $aemail = norm_email((string)($_POST['aemail'] ?? ''));
    $apass = (string)($_POST['apass'] ?? '');
    $vals = ['name' => $name, 'user' => $user, 'aname' => $aname, 'aemail' => $aemail];
    if (!preg_match('/^[A-Za-z0-9_]{1,64}$/', $name) || !preg_match('/^[A-Za-z0-9_]{1,64}$/', $user)) {
        $error = 'Database and user names may only have English letters, digits and _ (for example batscompany_obe).';
    } elseif ($aname === '' || !filter_var($aemail, FILTER_VALIDATE_EMAIL)) {
        $error = 'Enter the admin name and a valid admin email.';
    } elseif (mb_strlen($apass) < 8) {
        $error = 'The admin password needs at least 8 characters.';
    } else {
        try {
            // for safety only this server's own MySQL (localhost) can be used
            $pdo = connect('localhost', $name, $user, $pass);
            create_schema($pdo);
            create_admin($pdo, $aname, $aemail, $apass);
            $cfg = "<?php\n// Created by the setup page. Do not share this file.\nreturn " . var_export(['driver' => 'mysql', 'host' => 'localhost', 'name' => $name, 'user' => $user, 'pass' => $pass], true) . ";\n";
            if (@file_put_contents(config_path(), $cfg, LOCK_EX) === false) {
                $error = 'Could not write api/config.php. In File Manager set the api folder permission to 755 and try again.';
            } else {
                @chmod(config_path(), 0640);
                html_page('Setup finished', '<h1>Setup finished</h1><p class="ok">The tables and the admin account are ready. Sign in with the admin email and password you just entered.</p><p><a href="../">Open the OBE system</a></p>');
            }
        } catch (Throwable $e) {
            error_log('obe install: ' . $e->getMessage());
            $error = 'Could not connect to the database. Check the database name, user and password, and that the user has ALL PRIVILEGES on the database.';
        }
    }
}

$h = fn($s) => htmlspecialchars((string)$s);
html_page('OBE system setup', '<h1>OBE system - database setup</h1>'
    . '<p>Use the database and user you created in cPanel &gt; MySQL Databases (full names, they usually start with the cPanel username and an underscore).</p>'
    . ($error ? '<p class="err">' . $h($error) . '</p>' : '')
    . '<form method="post">'
    . '<label for="name">Database name</label><input id="name" name="name" required value="' . $h($vals['name']) . '" autocomplete="off">'
    . '<label for="user">Database user</label><input id="user" name="user" required value="' . $h($vals['user']) . '" autocomplete="off">'
    . '<label for="pass">Database user password</label><input id="pass" name="pass" type="password" required autocomplete="new-password">'
    . '<h1 style="margin-top:22px">First admin account</h1>'
    . '<label for="aname">Admin full name</label><input id="aname" name="aname" required value="' . $h($vals['aname']) . '">'
    . '<label for="aemail">Admin email (used to sign in)</label><input id="aemail" name="aemail" type="email" required value="' . $h($vals['aemail']) . '">'
    . '<label for="apass">Admin password (at least 8 characters)</label><input id="apass" name="apass" type="password" minlength="8" required autocomplete="new-password">'
    . '<button type="submit">Set up</button></form>');
