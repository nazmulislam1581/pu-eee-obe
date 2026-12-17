import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:web/web.dart' as web;

import '../models.dart';

/// An error answer from the server (the message is shown to the user).
class ApiException implements Exception {
  final String message;
  final int status;
  final Map<String, dynamic> data;
  ApiException(this.message, [this.status = 0, this.data = const {}]);
  bool get needsVerify => data['needsVerify'] == true;
  @override
  String toString() => message;
}

/// Address of the API.
/// - `--dart-define=API_BASE=...` at build time wins.
/// - On GitHub Pages the live server at batscompany.com/obe is used.
/// - Otherwise the `api/index.php` next to the app (batscompany.com/obe/api/index.php).
Uri _apiUri() {
  const fromBuild = String.fromEnvironment('API_BASE');
  if (fromBuild.isNotEmpty) return Uri.parse(fromBuild);
  final here = Uri.base;
  final elsewhere = here.host.endsWith('github.io') || !here.scheme.startsWith('http');
  if (elsewhere) return Uri.parse('https://batscompany.com/obe/api/index.php');
  return here.removeFragment().replace(query: '').resolve('api/index.php');
}

/// The sign-in token is kept in the browser (localStorage) so a refresh does not sign the user out.
class TokenStore {
  static const _key = 'obe_token';
  static String? read() {
    try {
      return web.window.localStorage.getItem(_key);
    } catch (_) {
      return null;
    }
  }

  static void write(String? token) {
    try {
      if (token == null) {
        web.window.localStorage.removeItem(_key);
      } else {
        web.window.localStorage.setItem(_key, token);
      }
    } catch (_) {
      // private mode without storage: the sign-in lasts for this tab only
    }
  }
}

class Fetched {
  final Map<String, dynamic> data;
  final bool changed;
  const Fetched(this.data, this.changed);
}

class Api {
  static final Uri base = _apiUri();
  static final http.Client _client = http.Client();
  static final Map<String, (String, Map<String, dynamic>)> _cache = {};

  static Uri _uri(String action, Map<String, String>? query) => base.replace(queryParameters: {...base.queryParameters, 'action': action, ...?query});

  static Map<String, dynamic> _decode(http.Response res) {
    try {
      final d = jsonDecode(utf8.decode(res.bodyBytes));
      return d is Map<String, dynamic> ? d : <String, dynamic>{};
    } catch (_) {
      throw ApiException('The server did not answer correctly (${res.statusCode}).', res.statusCode);
    }
  }

  static Future<http.Response> _send(Future<http.Response> Function() run) async {
    try {
      return await run().timeout(const Duration(seconds: 60));
    } catch (_) {
      throw ApiException('Cannot reach the server. Check the internet connection.');
    }
  }

  static void _check(String action, http.Response res, Map<String, dynamic> data) {
    if (res.statusCode == 401 && action != 'login') Auth.instance._signedOutByServer();
    if (res.statusCode >= 400) {
      throw ApiException((data['error'] as String?) ?? 'Problem (${res.statusCode}).', res.statusCode, data);
    }
  }

  /// POST (or GET when [body] is null) without caching.
  static Future<Map<String, dynamic>> call(String action, {Map<String, Object?>? body, Map<String, String>? query}) async {
    final uri = _uri(action, query);
    final headers = <String, String>{
      if (body != null) 'Content-Type': 'application/json',
      if (Auth.instance.token != null) 'X-Auth-Token': Auth.instance.token!,
    };
    final res = await _send(() => body == null ? _client.get(uri, headers: headers) : _client.post(uri, headers: headers, body: jsonEncode(body)));
    final data = _decode(res);
    _check(action, res, data);
    return data;
  }

  /// GET that remembers the answer: when the server says "unchanged" (304 / same ETag) [Fetched.changed] is false.
  static Future<Fetched> fetch(String action, Map<String, String> query) async {
    final uri = _uri(action, query);
    final key = uri.toString();
    final cached = _cache[key];
    final headers = <String, String>{
      if (Auth.instance.token != null) 'X-Auth-Token': Auth.instance.token!,
      if (cached != null && cached.$1.isNotEmpty) 'If-None-Match': cached.$1,
    };
    final res = await _send(() => _client.get(uri, headers: headers));
    if (res.statusCode == 304 && cached != null) return Fetched(cached.$2, false);
    final data = _decode(res);
    _check(action, res, data);
    final etag = res.headers['etag'] ?? '';
    final same = cached != null && (etag.isNotEmpty ? cached.$1 == etag : jsonEncode(cached.$2) == jsonEncode(data));
    _cache[key] = (etag, data);
    return Fetched(data, !same);
  }

  static void clearCache() => _cache.clear();
}

/// Who is signed in. The app listens to this.
class Auth extends _Notifier {
  Auth._();
  static final Auth instance = Auth._();

  String? token;
  String email = '';
  String name = '';
  Staff? staff; // null: not on the (active) staff list
  bool ready = false;
  String? bootError;

  bool get signedIn => token != null && email.isNotEmpty;

  void _apply(Map<String, dynamic> d) {
    final p = d['profile'] as Map<String, dynamic>? ?? const {};
    email = (p['email'] ?? '').toString().toLowerCase();
    name = (p['name'] ?? '').toString();
    final s = d['staff'];
    staff = s is Map ? Staff.fromMap(email, Map<String, dynamic>.from(s)) : null;
  }

  /// When the app opens: continue an earlier sign-in if the token is still good.
  Future<void> init() async {
    token = TokenStore.read();
    if (token != null) {
      try {
        _apply(await Api.call('me'));
      } on ApiException catch (e) {
        if (e.status == 401) {
          token = null;
          TokenStore.write(null);
        } else {
          bootError = e.message;
        }
      }
    }
    ready = true;
    notifyListeners();
  }

  Future<void> retry() async {
    bootError = null;
    ready = false;
    notifyListeners();
    await init();
  }

  /// Reloads the staff entry (after the admin changed it).
  Future<Staff?> reloadStaff() async {
    _apply(await Api.call('me'));
    notifyListeners();
    return staff;
  }

  Future<void> login(String email, String password) async {
    final d = await Api.call('login', body: {'email': email, 'password': password});
    token = d['token'] as String?;
    TokenStore.write(token);
    Api.clearCache();
    _apply(await Api.call('me'));
    bootError = null;
    notifyListeners();
  }

  /// Returns the message to show (the account needs email verification before the first sign-in).
  Future<String> register(String name, String email, String password) async {
    final d = await Api.call('register', body: {'name': name, 'email': email, 'password': password});
    return (d['message'] as String?) ?? 'Account created. Check your email to verify it.';
  }

  Future<String> resendVerification(String email) async {
    final d = await Api.call('resend_verify', body: {'email': email});
    return (d['message'] as String?) ?? 'Verification email sent.';
  }

  Future<String> requestReset(String email) async {
    final d = await Api.call('reset_request', body: {'email': email});
    return (d['message'] as String?) ?? 'Password reset link sent.';
  }

  Future<void> signOut() async {
    try {
      await Api.call('logout', body: const {});
    } catch (_) {}
    _clear();
  }

  void _signedOutByServer() {
    if (token != null) _clear();
  }

  void _clear() {
    token = null;
    email = '';
    name = '';
    staff = null;
    bootError = null;
    TokenStore.write(null);
    Api.clearCache();
    notifyListeners();
  }
}

/// Tiny ChangeNotifier replacement so this file needs no Flutter import.
abstract class _Notifier {
  final List<void Function()> _listeners = [];
  void addListener(void Function() l) => _listeners.add(l);
  void removeListener(void Function() l) => _listeners.remove(l);
  void notifyListeners() {
    for (final l in List.of(_listeners)) {
      l();
    }
  }
}
