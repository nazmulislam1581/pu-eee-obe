import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:http/http.dart' as http;

import 'firebase_options.dart';

/// Connects to Firebase.
///
/// On Firebase Hosting the configuration is served automatically at
/// /__/firebase/init.json, so a deployed site needs no code changes.
/// For local development (`flutter run -d chrome`) fill in lib/firebase_options.dart
/// (e.g. with `flutterfire configure`).
Future<String?> initFirebase() async {
  FirebaseOptions? opts;
  try {
    final r = await http.get(Uri.parse('/__/firebase/init.json')).timeout(const Duration(seconds: 6));
    if (r.statusCode == 200) {
      final m = jsonDecode(r.body) as Map<String, dynamic>;
      opts = FirebaseOptions(
        apiKey: m['apiKey'] as String,
        appId: m['appId'] as String,
        messagingSenderId: (m['messagingSenderId'] ?? '') as String,
        projectId: m['projectId'] as String,
        authDomain: m['authDomain'] as String?,
        storageBucket: m['storageBucket'] as String?,
        measurementId: m['measurementId'] as String?,
      );
    }
  } catch (_) {
    // not on Firebase Hosting
  }
  opts ??= DefaultFirebaseOptions.web;
  if (opts.apiKey.startsWith('REPLACE')) {
    return 'Firebase is not configured yet. Deploy to Firebase Hosting, or fill in lib/firebase_options.dart '
        '(run "flutterfire configure") for local testing.';
  }
  try {
    await Firebase.initializeApp(options: opts);
    return null;
  } catch (e) {
    return 'Could not connect to Firebase: $e';
  }
}
