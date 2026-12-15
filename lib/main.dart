import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import 'engine/obe_engine.dart';
import 'firebase_init.dart';
import 'models.dart';
import 'services/db.dart';
import 'ui/admin_home.dart';
import 'ui/common.dart';
import 'ui/login_page.dart';
import 'ui/teacher_home.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final error = await initFirebase();
  runApp(ObeApp(startupError: error));
}

class ObeApp extends StatelessWidget {
  final String? startupError;
  const ObeApp({super.key, this.startupError});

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
      home: startupError != null ? MessagePage(title: 'Setup needed', message: startupError!) : const AuthGate(),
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

/// Signed out -> login; not verified -> verify; not on staff list -> blocked; else admin / teacher home.
class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.userChanges(),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        final user = snap.data;
        if (user == null) return const LoginPage();
        if (!user.emailVerified) return VerifyEmailPage(user: user);
        return StaffGate(key: ValueKey(user.uid), user: user);
      },
    );
  }
}

class VerifyEmailPage extends StatelessWidget {
  final User user;
  const VerifyEmailPage({super.key, required this.user});

  @override
  Widget build(BuildContext context) {
    return MessagePage(
      title: 'Verify your email',
      message: 'A verification link was sent to ${user.email}. Open the link from your inbox (check Spam too), '
          'then press "I have verified".',
      actions: [
        FilledButton(
          onPressed: () async {
            await user.reload();
            await FirebaseAuth.instance.currentUser?.getIdToken(true);
            final u = FirebaseAuth.instance.currentUser;
            if (context.mounted && u != null && !u.emailVerified) {
              snack(context, 'Not verified yet. Please open the link in the email first.', error: true);
            }
          },
          child: const Text('I have verified'),
        ),
        OutlinedButton(
          onPressed: () async {
            try {
              await user.sendEmailVerification();
              if (context.mounted) snack(context, 'Verification email sent again.');
            } catch (e) {
              if (context.mounted) snack(context, '$e', error: true);
            }
          },
          child: const Text('Send again'),
        ),
        TextButton(onPressed: () => FirebaseAuth.instance.signOut(), child: const Text('Sign out')),
      ],
    );
  }
}

class StaffGate extends StatefulWidget {
  final User user;
  const StaffGate({super.key, required this.user});
  @override
  State<StaffGate> createState() => _StaffGateState();
}

class _StaffGateState extends State<StaffGate> {
  late Future<Staff?> _staff;

  @override
  void initState() {
    super.initState();
    _staff = _load();
  }

  Future<Staff?> _load() async {
    await widget.user.getIdToken(true); // make sure the token carries email_verified
    return Db.I.staffFor(widget.user.email ?? '');
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Staff?>(
      future: _staff,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        final staff = snap.data;
        if (snap.hasError || staff == null || !staff.active) {
          return MessagePage(
            title: 'Access not granted',
            message: snap.hasError
                ? 'Could not check your access: ${snap.error}'
                : '${widget.user.email} is not on the staff list (or is inactive). Ask the OBE admin to add this email, '
                    'then sign in again.',
            actions: [
              FilledButton(onPressed: () => setState(() => _staff = _load()), child: const Text('Try again')),
              TextButton(onPressed: () => FirebaseAuth.instance.signOut(), child: const Text('Sign out')),
            ],
          );
        }
        return StreamBuilder<ObeSettings>(
          stream: Db.I.settings(),
          builder: (context, s) {
            if (!s.hasData) {
              if (s.hasError) {
                return MessagePage(title: 'Error', message: '${s.error}');
              }
              return const Scaffold(body: Center(child: CircularProgressIndicator()));
            }
            final session = Session(staff, s.data!, widget.user);
            return staff.isAdmin ? AdminHome(session: session) : TeacherHome(session: session);
          },
        );
      },
    );
  }
}
