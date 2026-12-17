import 'package:flutter/material.dart';

import '../services/api.dart';
import 'common.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _pass = TextEditingController();
  final _pass2 = TextEditingController();
  bool _register = false;
  bool _busy = false;
  String? _error;
  String? _info; // e.g. 'verification link sent'
  bool _needsVerify = false;

  String _msg(Object e) => e is ApiException ? e.message : e.toString();

  Future<void> _submit() async {
    final email = _email.text.trim().toLowerCase();
    if (email.isEmpty || _pass.text.isEmpty) {
      setState(() => _error = 'Enter email and password.');
      return;
    }
    if (_register && _pass.text != _pass2.text) {
      setState(() => _error = 'Passwords do not match.');
      return;
    }
    if (_register && _pass.text.length < 8) {
      setState(() => _error = 'Use at least 8 characters for the password.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
      _needsVerify = false;
    });
    try {
      if (_register) {
        final m = await Auth.instance.register(_name.text.trim(), email, _pass.text);
        if (mounted) {
          setState(() {
            _register = false;
            _info = m;
            _pass.clear();
            _pass2.clear();
          });
        }
      } else {
        await Auth.instance.login(email, _pass.text);
      }
    } catch (e) {
      setState(() {
        _error = _msg(e);
        _needsVerify = e is ApiException && e.needsVerify;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resend() async {
    final email = _email.text.trim().toLowerCase();
    try {
      final m = await Auth.instance.resendVerification(email);
      if (mounted) {
        setState(() {
          _error = null;
          _needsVerify = false;
          _info = m;
        });
      }
    } catch (e) {
      setState(() => _error = _msg(e));
    }
  }

  Future<void> _forgot() async {
    final email = _email.text.trim().toLowerCase();
    if (email.isEmpty) {
      setState(() => _error = 'Type your email first, then press "Forgot password".');
      return;
    }
    try {
      final m = await Auth.instance.requestReset(email);
      if (mounted) snack(context, m);
    } catch (e) {
      setState(() => _error = _msg(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF2F6FA),
      body: Center(
        child: SingleChildScrollView(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: AutofillGroup(
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Image.asset('assets/pu_logo.jpg', height: 84, errorBuilder: (_, __, ___) => const Icon(Icons.school, size: 46, color: kBrand)),
                    const SizedBox(height: 8),
                    const Text('Prime University', textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: kBrand)),
                    const Text('Department of EEE  -  OBE Attainment System', textAlign: TextAlign.center),
                    const SizedBox(height: 22),
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(value: false, label: Text('Sign in')),
                        ButtonSegment(value: true, label: Text('Register')),
                      ],
                      selected: {_register},
                      onSelectionChanged: (s) => setState(() {
                        _register = s.first;
                        _error = null;
                      }),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _email,
                      autofillHints: const [AutofillHints.email],
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(labelText: 'Email', border: OutlineInputBorder()),
                    ),
                    if (_register) ...[
                      const SizedBox(height: 12),
                      TextField(
                        controller: _name,
                        autofillHints: const [AutofillHints.name],
                        decoration: const InputDecoration(labelText: 'Full name', border: OutlineInputBorder()),
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextField(
                      controller: _pass,
                      obscureText: true,
                      autofillHints: [_register ? AutofillHints.newPassword : AutofillHints.password],
                      decoration: const InputDecoration(labelText: 'Password', border: OutlineInputBorder()),
                      onSubmitted: (_) => _register ? null : _submit(),
                    ),
                    if (_register) ...[
                      const SizedBox(height: 12),
                      TextField(
                        controller: _pass2,
                        obscureText: true,
                        decoration: const InputDecoration(labelText: 'Confirm password', border: OutlineInputBorder()),
                        onSubmitted: (_) => _submit(),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Register with the email the admin added to the staff list. A verification link will be sent to that email.',
                        style: TextStyle(fontSize: 12, color: Colors.black54),
                      ),
                    ],
                    if (_info != null) ...[
                      const SizedBox(height: 12),
                      Text(_info!, style: TextStyle(color: Colors.green.shade800)),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Text(_error!, style: TextStyle(color: Colors.red.shade700)),
                      if (_needsVerify) TextButton(onPressed: _resend, child: const Text('Send the verification email again')),
                    ],
                    const SizedBox(height: 18),
                    FilledButton(
                      onPressed: _busy ? null : _submit,
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: _busy
                            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                            : Text(_register ? 'Create account' : 'Sign in'),
                      ),
                    ),
                    if (!_register) TextButton(onPressed: _forgot, child: const Text('Forgot password?')),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
