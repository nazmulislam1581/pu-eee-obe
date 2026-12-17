import 'package:flutter/material.dart';

import '../models.dart';
import '../services/db.dart';
import 'common.dart';

class AdminStaff extends StatelessWidget {
  final Session session;
  const AdminStaff({super.key, required this.session});

  Future<void> _edit(BuildContext context, Staff? s) async {
    final email = TextEditingController(text: s?.email ?? '');
    final name = TextEditingController(text: s?.name ?? '');
    var role = s?.role ?? 'teacher';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text(s == null ? 'Add staff member' : 'Edit ${s.email}'),
          content: SizedBox(
            width: 420,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: email, enabled: s == null, decoration: const InputDecoration(labelText: 'Email (used to sign in)')),
              TextField(controller: name, decoration: const InputDecoration(labelText: 'Full name (shown on reports)')),
              const SizedBox(height: 10),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'teacher', label: Text('Teacher')),
                  ButtonSegment(value: 'admin', label: Text('Admin')),
                ],
                selected: {role},
                onSelectionChanged: (v) => set(() => role = v.first),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Save')),
          ],
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    final e = email.text.trim().toLowerCase();
    if (!e.contains('@')) {
      snack(context, 'Enter a valid email.', error: true);
      return;
    }
    await busy(context, () => Db.I.saveStaff(Staff(email: e, name: name.text.trim(), role: role, active: s?.active ?? true)),
        done: s == null ? 'Added. Ask $e to open the site and Register with this email.' : 'Saved.');
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<AppUser>>(
      stream: Db.I.users(),
      builder: (context, usnap) => _list(context, {for (final u in usnap.data ?? const <AppUser>[]) u.email.toLowerCase(): u}),
    );
  }

  Widget _list(BuildContext context, Map<String, AppUser> users) {
    return StreamBuilder<List<Staff>>(
      stream: Db.I.staffList(),
      builder: (context, snap) {
        if (snap.hasError) return Center(child: Text('Error: ${snap.error}'));
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        final list = snap.data!;
        return ListView(padding: const EdgeInsets.all(16), children: [
          Row(children: [
            FilledButton.icon(onPressed: () => _edit(context, null), icon: const Icon(Icons.person_add), label: const Text('Add teacher / admin')),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                'Only emails on this list can use the system. After adding, the person opens the site, chooses Register, '
                'and verifies the email. Teachers see only the courses assigned to them.',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
              ),
            ),
          ]),
          const SizedBox(height: 12),
          Card(
            child: Column(children: [
              for (final s in list)
                ListTile(
                  leading: CircleAvatar(child: Text(s.name.isEmpty ? '?' : s.name[0].toUpperCase())),
                  title: Text(s.name.isEmpty ? '(no name)' : s.name),
                  subtitle: Text('${s.email}  |  ${s.isAdmin ? 'Admin' : 'Teacher'}${s.active ? '' : '  |  INACTIVE'}'
                      '  |  ${users[s.email.toLowerCase()] == null ? 'not registered yet' : users[s.email.toLowerCase()]!.verified ? 'registered, email verified' : 'registered, email NOT verified'}'),
                  trailing: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
                    if (users[s.email.toLowerCase()] != null && !users[s.email.toLowerCase()]!.verified)
                      TextButton(
                        onPressed: () async {
                          if (await confirm(context, 'Verify ${s.email}?', 'Use this only if you know this person owns the email and the verification mail did not arrive.', ok: 'Verify')) {
                            if (context.mounted) await busy(context, () => Db.I.verifyUser(s.email), done: 'Verified.');
                          }
                        },
                        child: const Text('Verify'),
                      ),
                    Switch(
                      value: s.active,
                      onChanged: s.email == session.email
                          ? null
                          : (v) => busy(context, () => Db.I.saveStaff(Staff(email: s.email, name: s.name, role: s.role, active: v))),
                    ),
                    IconButton(icon: const Icon(Icons.edit), onPressed: () => _edit(context, s)),
                    IconButton(
                      icon: const Icon(Icons.delete_outline),
                      onPressed: s.email == session.email
                          ? null
                          : () async {
                              if (await confirm(context, 'Remove ${s.email}?', 'They will lose access. Their course offerings remain.',
                                  ok: 'Remove', danger: true)) {
                                if (context.mounted) await busy(context, () => Db.I.deleteStaff(s.email), done: 'Removed.');
                              }
                            },
                    ),
                  ]),
                ),
            ]),
          ),
        ]);
      },
    );
  }
}
