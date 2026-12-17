import 'package:flutter/material.dart';

import 'engine/obe_engine.dart';
import 'models.dart';
import 'services/api.dart';
import 'services/db.dart';
import 'ui/admin_home.dart';
import 'ui/common.dart';
import 'ui/login_page.dart';
import 'ui/teacher_home.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ObeApp());
  Auth.instance.init();
}

class ObeApp extends StatelessWidget {
  const ObeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PU EEE - OBE Attainment',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: kBrand,
        useMaterial3: true,
        visualDensity: VisualDensity.compact,
        cardTheme: const CardThemeData(elevation: 1),
      ),
      home: const AuthGate(),
    );
  }
}

class MessagePage extends StatelessWidget {
  final String title;
  final String message;
  final List<Widget> actions;
  const MessagePage({super.key, required this.title, required this.message, this.actions = const []});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: kBrand)),
                const SizedBox(height: 12),
                Text(message),
                const SizedBox(height: 20),
                Wrap(spacing: 10, runSpacing: 10, children: actions),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Signed out -> login; not on the staff list -> blocked; else admin / teacher home.
/// (The server only gives a token to people whose email is verified.)
class AuthGate extends StatefulWidget {
  const AuthGate({super.key});
  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  final Auth _auth = Auth.instance;

  @override
  void initState() {
    super.initState();
    _auth.addListener(_rebuild);
  }

  @override
  void dispose() {
    _auth.removeListener(_rebuild);
    super.dispose();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (!_auth.ready) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (_auth.bootError != null) {
      return MessagePage(
        title: 'Cannot reach the server',
        message: _auth.bootError!,
        actions: [
          FilledButton(onPressed: _auth.retry, child: const Text('Try again')),
          TextButton(onPressed: _auth.signOut, child: const Text('Sign out')),
        ],
      );
    }
    if (!_auth.signedIn) return const LoginPage();
    final staff = _auth.staff;
    if (staff == null || !staff.active) {
      return MessagePage(
        title: 'Access not granted',
        message: '${_auth.email} is not on the staff list (or is inactive). Ask the OBE admin to add this email, then sign in again.',
        actions: [
          FilledButton(
            onPressed: () async {
              try {
                await _auth.reloadStaff();
              } catch (e) {
                if (context.mounted) snack(context, '$e', error: true);
              }
            },
            child: const Text('Try again'),
          ),
          TextButton(onPressed: _auth.signOut, child: const Text('Sign out')),
        ],
      );
    }
    return SettingsGate(key: ValueKey(_auth.email), staff: staff);
  }
}

class SettingsGate extends StatelessWidget {
  final Staff staff;
  const SettingsGate({super.key, required this.staff});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<ObeSettings>(
      stream: Db.I.settings(),
      builder: (context, s) {
        if (!s.hasData) {
          if (s.hasError) {
            return MessagePage(title: 'Error', message: '${s.error}', actions: [TextButton(onPressed: Auth.instance.signOut, child: const Text('Sign out'))]);
          }
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        final session = Session(staff, s.data!);
        return staff.isAdmin ? AdminHome(session: session) : TeacherHome(session: session);
      },
    );
  }
}
